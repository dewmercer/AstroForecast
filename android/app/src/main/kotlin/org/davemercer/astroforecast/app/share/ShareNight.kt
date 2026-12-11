package org.davemercer.astroforecast.app.share

import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import androidx.core.content.FileProvider
import java.io.File

/** Shares a night: its text always, and a picture of the night when there is one. */
object ShareNight {
    const val AUTHORITY = "org.davemercer.astroforecast.android.share"

    fun share(context: Context, text: String, image: Bitmap?) {
        val intent = Intent(Intent.ACTION_SEND).putExtra(Intent.EXTRA_TEXT, text)
        val uri = image?.let { bitmap ->
            runCatching {
                val file = File(context.cacheDir, "share/night.png").apply { parentFile?.mkdirs() }
                file.outputStream().use { bitmap.compress(Bitmap.CompressFormat.PNG, 100, it) }
                FileProvider.getUriForFile(context, AUTHORITY, file)
            }.getOrNull()
        }
        if (uri != null) {
            intent.type = "image/png"
            intent.putExtra(Intent.EXTRA_STREAM, uri)
            intent.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        } else {
            intent.type = "text/plain"
        }
        context.startActivity(Intent.createChooser(intent, null).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
    }
}
