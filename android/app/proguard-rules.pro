# android/app/proguard-rules.pro
#
# Purpose:
#   R8 rules for the release build.
#
# Copyright (c) 2026 David Mercer
# SPDX-License-Identifier: MIT

# R8 rules for the release build. kotlinx.serialization, Compose, WorkManager and Glance ship their own consumer
# rules; the workers are created by class name from WorkManager's database.
-keep class org.davemercer.astroforecast.app.alert.EveningWorker { <init>(...); }
-keep class org.davemercer.astroforecast.app.widget.WidgetRefreshWorker { <init>(...); }
