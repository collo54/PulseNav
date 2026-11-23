package com.pulsenav.app

import com.google.firebase.appcheck.AppCheckProviderFactory
import com.google.firebase.appcheck.playintegrity.PlayIntegrityAppCheckProviderFactory

/** Release (and profile) source set: Play Integrity. Contains no debug provider. */
object AppCheckFactoryProvider {
    /** Value reported as `appCheckProvider` in route events. */
    const val NAME = "playIntegrity"

    fun factory(): AppCheckProviderFactory = PlayIntegrityAppCheckProviderFactory.getInstance()
}
