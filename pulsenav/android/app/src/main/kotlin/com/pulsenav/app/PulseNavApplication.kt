package com.pulsenav.app

import android.app.Application
import com.google.firebase.FirebaseApp
import com.google.firebase.appcheck.FirebaseAppCheck

/**
 * Application entry point. Initializes Firebase natively before any Activity starts.
 *
 * MANUAL SETUP CHECKLIST (done by hand, never committed with secrets):
 *  1. Register a new Android app `com.pulsenav.app` in the Firebase console and add the
 *     debug and release SHA-256 fingerprints.
 *  2. Download `google-services.json` into `android/app/`. It is git-ignored; do not commit it.
 *  3. Run `flutterfire configure` to regenerate `lib/firebase_options.dart` locally.
 *  4. The old `com.pulsenav.pulsenav` registration is no longer used.
 *
 * Requires `firebase_core` in pubspec.yaml (supplies the firebase-common dependency).
 */
class PulseNavApplication : Application() {
    override fun onCreate() {
        super.onCreate()
        FirebaseApp.initializeApp(this)
        // Must run before any Firebase AI Logic request. The factory comes from the build
        // variant's source set (debug provider in debug, Play Integrity otherwise).
        FirebaseAppCheck.getInstance().installAppCheckProviderFactory(AppCheckFactoryProvider.factory())
    }
}
