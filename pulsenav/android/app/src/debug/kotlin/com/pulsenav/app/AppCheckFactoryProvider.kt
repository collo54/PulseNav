package com.pulsenav.app

import com.google.firebase.appcheck.AppCheckProviderFactory
import com.google.firebase.appcheck.debug.DebugAppCheckProviderFactory

/**
 * Debug source set: App Check debug provider. Firebase prints the debug token to Logcat on first
 * run; register it by hand in the Firebase console. The token is never stored in the repository.
 */
object AppCheckFactoryProvider {
    /** Value reported as `appCheckProvider` in route events. */
    const val NAME = "debug"

    fun factory(): AppCheckProviderFactory = DebugAppCheckProviderFactory.getInstance()
}
