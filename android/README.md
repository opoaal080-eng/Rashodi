# Neon Finance Android 1.0

Native Kotlin / Jetpack Compose implementation, Android 8+. Build: Java 17, Android SDK 35, Gradle 8.9, `gradle -p android :app:testDebugUnitTest :app:assembleDebug`.

Five screens: dashboard, operations, savings goals, budgets and analytics. Local storage only; no INTERNET permission. SMS import is opt-in and limited to sender 900; historical import requires READ_SMS. Android may restrict these permissions depending on installer and device. Notification import is separately opt-in, with a package filter ru.sberbankmobile. No raw SMS is retained. Incoming transfers with sender or positive sign are income; unsigned SMS transfers without sender are expenses. Failed payments and verification codes are ignored. Duplicate filtering is heuristic between SMS and push and not guaranteed for all formats.

JSON export/restore uses the iOS snapshot fields and Apple reference-date seconds. Restoration replaces current data and disables automatic imports; backup does not transfer deduplication history. Do not reimport the same historical SMS after restoring without checking for duplicates. Debug APK is for testing; signing may vary between CI runs. Real device SMS, notification formats, UI, and cross-platform backup compatibility require testing.
