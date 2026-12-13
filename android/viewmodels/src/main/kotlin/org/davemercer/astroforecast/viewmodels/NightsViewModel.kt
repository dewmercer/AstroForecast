package org.davemercer.astroforecast.viewmodels

import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import org.davemercer.astroforecast.core.forecast.ForecastBuilder
import org.davemercer.astroforecast.core.forecast.NightForecast
import org.davemercer.astroforecast.core.forecast.TonightSummary
import org.davemercer.astroforecast.core.models.Place
import org.davemercer.astroforecast.core.openmeteo.ForecastBundle
import org.davemercer.astroforecast.core.openmeteo.ForecastResult
import org.davemercer.astroforecast.core.openmeteo.OpenMeteoClient
import org.davemercer.astroforecast.core.openmeteo.OpenMeteoException
import org.davemercer.astroforecast.core.openmeteo.WeatherModel
import org.davemercer.astroforecast.core.seeing.ScoringOptions
import java.time.LocalDate
import java.util.UUID

enum class NightsState {
    Loading,
    /** Nights are listed and one with dark hours is shown in detail. */
    Forecast,
    /** Nights are listed, but none has dark hours left (e.g. the midnight sun). */
    NoDarkHours,
    /** The forecast failed and there is no saved copy; [NightsViewModel.errorMessage] says why. */
    Unavailable,
    /** No current location and no saved place. */
    NoPlace,
}

/**
 * The main screen's state: the selected place's nights, the selected night's detail, and freshness. A port of
 * NightsViewModel.cs (the Mac `ForecastViewModel`). Loads run in [scope]; the network and cache run on [io].
 */
class NightsViewModel(
    private val client: OpenMeteoClient,
    private val store: AppStore,
    private val strings: Strings,
    private val display: DisplayContext,
    private val scope: CoroutineScope,
    private val io: CoroutineDispatcher = Dispatchers.IO,
    private val now: () -> Double = { System.currentTimeMillis() / 1000.0 },
) {
    private class Source(val bundle: ForecastBundle, val place: Place)

    private var source: Source? = null
    private var loadJob: Job? = null
    private var generation = 0
    private var pendingNight: Pair<UUID, LocalDate>? = null

    private val _state = MutableStateFlow(NightsState.Loading)
    private val _nights = MutableStateFlow<List<NightCardViewModel>>(emptyList())
    private val _selectedNight = MutableStateFlow<NightCardViewModel?>(null)
    private val _detail = MutableStateFlow<NightDetailViewModel?>(null)
    private val _isStale = MutableStateFlow(false)
    private val _isDimmed = MutableStateFlow(false)
    private val _staleBanner = MutableStateFlow<String?>(null)
    private val _errorMessage = MutableStateFlow<String?>(null)
    private val _isRefreshing = MutableStateFlow(false)

    val state: StateFlow<NightsState> = _state.asStateFlow()
    val nights: StateFlow<List<NightCardViewModel>> = _nights.asStateFlow()
    val selectedNight: StateFlow<NightCardViewModel?> = _selectedNight.asStateFlow()
    val detail: StateFlow<NightDetailViewModel?> = _detail.asStateFlow()
    /** The forecast is a saved copy served because fetching failed. */
    val isStale: StateFlow<Boolean> = _isStale.asStateFlow()
    /** Stale and older than [TonightSummary.STALE_AFTER] (6 h): the list is shown dimmed. */
    val isDimmed: StateFlow<Boolean> = _isDimmed.asStateFlow()
    val staleBanner: StateFlow<String?> = _staleBanner.asStateFlow()
    val errorMessage: StateFlow<String?> = _errorMessage.asStateFlow()
    /** A load is in flight (pull-to-refresh shows progress). */
    val isRefreshing: StateFlow<Boolean> = _isRefreshing.asStateFlow()

    /** The weather model the nights on screen came from. */
    var shownModel: WeatherModel = WeatherModel.BestMatch
        private set

    /** Whether the chosen weather model differs from the one on screen, so a rebuild is not enough. */
    val needsLoad: Boolean get() = source != null && shownModel != store.settings.value.weatherModel

    /** Whether a load also warms the other places' caches, in one combined request (the app turns it on). */
    var prefetchesOtherPlaces = false

    /** Warming the other places' caches, after the last load. */
    var prefetch: Job? = null
        private set

    val place: Place? get() = store.selectedPlace

    /** Shows a night in detail. A night without dark hours, or null, shows the default night instead. */
    fun selectNight(id: Double?) {
        val card = _nights.value.firstOrNull { it.id == id }
        val chosen = if (card != null && card.hasHours) card else defaultCard(null)
        if (chosen?.id == _selectedNight.value?.id) return
        _selectedNight.value = chosen
        _detail.value = chosen?.let(::detailFor)
    }

    /** Shows another place and loads it. */
    fun selectPlace(id: UUID): Job {
        store.selectedPlaceId = id
        return load()
    }

    /**
     * Opens a night from a notification or link: shows its place, then selects that night once the forecast is in.
     * An unknown place or a night no longer forecast shows the default.
     */
    fun openNight(placeId: UUID, date: LocalDate): Job {
        if (store.allPlaces.none { it.id == placeId }) return load()
        pendingNight = placeId to date
        if (store.selectedPlaceId != placeId) store.selectedPlaceId = placeId
        return load()
    }

    /**
     * Loads the selected place, cancelling a load still in flight. Reloading the place on screen keeps its nights
     * visible while it runs; another place shows Loading rather than the wrong place's nights.
     */
    fun load(forceRefresh: Boolean = false): Job {
        loadJob?.cancel()
        val mine = ++generation
        val place = store.selectedPlace
        if (place == null) {
            clear(NightsState.NoPlace, null)
            _isRefreshing.value = false
            return Job().apply { complete() }
        }
        val model = store.settings.value.weatherModel
        val showing = source?.place?.id == place.id && _state.value in setOf(NightsState.Forecast, NightsState.NoDarkHours)
        if (!showing) clear(NightsState.Loading, null)
        _isRefreshing.value = true
        val job = scope.launch {
            try {
                val result: ForecastResult = try {
                    withContext(io) { client.forecast(place.coordinate, model, forceRefresh) }
                } catch (e: CancellationException) {
                    throw e
                } catch (e: OpenMeteoException) {
                    clear(NightsState.Unavailable, message(e.failure, e.statusCode))
                    return@launch
                } catch (e: Exception) {
                    clear(NightsState.Unavailable, message(OpenMeteoException.Failure.OfflineNoCache, null))
                    return@launch
                }
                ensureActive()
                val keepSelection = if (source?.place?.id == place.id) _selectedNight.value?.id else null
                source = Source(result.bundle, place)
                shownModel = model
                _isStale.value = result.servedFromCacheAfterError
                present(keepSelection)
                if (!result.servedFromCacheAfterError) prefetchOtherPlaces(place, model)
            } finally {
                if (generation == mine) _isRefreshing.value = false
            }
        }
        loadJob = job
        return job
    }

    /**
     * Rebuilds the nights on screen from the forecast already loaded, after a settings change (units, time display,
     * ignoring the Moon, a Bortle class), without a fetch.
     */
    fun rebuild() {
        if (source == null || _state.value !in setOf(NightsState.Forecast, NightsState.NoDarkHours)) return
        present(_selectedNight.value?.id)
    }

    /** Fetches the other places' forecasts in the background, so switching to one needs no network. */
    private fun prefetchOtherPlaces(place: Place, model: WeatherModel) {
        if (!prefetchesOtherPlaces) return
        val others = store.allPlaces.filter { it.id != place.id }.map { it.coordinate }
        if (others.isEmpty()) return
        prefetch = scope.launch(io) { client.prefetch(others, model) }
    }

    private fun present(selectedId: Double?) {
        val source = source ?: return
        // The place as it is now: its Bortle class may have changed since the load.
        val place = store.allPlaces.firstOrNull { it.id == source.place.id } ?: source.place
        val now = now()
        val settings = store.settings.value
        val built = ForecastBuilder.build(source.bundle, place.coordinate, now, options = ScoringOptions(settings.ignoreMoonForDeepSky, place.bortle, settings.nightRating))
        val presenter = presenter(now)
        _nights.value = built.mapIndexed { i, night -> NightCardViewModel(night, i == 0, presenter) }
        _isDimmed.value = _isStale.value && now - source.bundle.fetchedAt > TonightSummary.STALE_AFTER
        _staleBanner.value = if (_isStale.value) {
            val text = text()
            text.t(
                "Offline — showing forecast from %@",
                formats(text).dateTime(source.bundle.fetchedAt, Formats.displayZone(source.bundle.weather.timeZone, settings.timeDisplay)),
            )
        } else {
            null
        }
        _errorMessage.value = null
        var selected = selectedId
        val pending = pendingNight
        if (pending != null && pending.first == place.id) {
            pendingNight = null
            selected = _nights.value.firstOrNull { it.hasHours && it.night.window.eveningDate == pending.second }?.id ?: selected
        }
        val card = defaultCard(selected)
        _selectedNight.value = card
        _detail.value = card?.let(::detailFor)
        _state.value = if (card == null) NightsState.NoDarkHours else NightsState.Forecast
    }

    private fun defaultCard(id: Double?): NightCardViewModel? {
        val night = NightForecast.defaultNight(id, _nights.value.map { it.night }) ?: return null
        return _nights.value.first { it.id == night.id }
    }

    private fun detailFor(card: NightCardViewModel): NightDetailViewModel {
        val place = source?.let { s -> store.allPlaces.firstOrNull { it.id == s.place.id } ?: s.place }
        return NightDetailViewModel(card.night, card.isTonight, presenter(now()), place)
    }

    private fun clear(state: NightsState, error: String?) {
        source = null
        _nights.value = emptyList()
        _selectedNight.value = null
        _detail.value = null
        _isStale.value = false
        _isDimmed.value = false
        _staleBanner.value = null
        _errorMessage.value = error
        _state.value = state
    }

    private fun message(failure: OpenMeteoException.Failure, status: Int?): String = when (failure) {
        OpenMeteoException.Failure.Http -> text().t("The forecast service returned an error (%lld). Try again later.", status ?: 0)
        OpenMeteoException.Failure.Decoding -> strings["The forecast data couldn’t be read. Try again later."]
        OpenMeteoException.Failure.OfflineNoCache -> strings["You’re offline and there’s no saved forecast for this place yet."]
    }

    private fun text() = Text(strings, display.locale)
    private fun formats(text: Text) = Formats(text, display, store.settings.value.clock)

    private fun presenter(now: Double): NightPresenter {
        val text = text()
        val formats = formats(text)
        return NightPresenter(text, formats, ScoreText(text, formats), store.settings.value, now)
    }
}
