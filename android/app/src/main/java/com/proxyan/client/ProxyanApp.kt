package com.proxyan.client

import android.app.Application
import android.content.Context
import com.proxyan.client.XrayBridge
import org.json.JSONObject

class ProxyanApp : Application() {
    override fun onCreate() {
        super.onCreate()
        SharedStore.init(this)
        try {
            XrayBridge.configureLowMemory()
        } catch (_: Throwable) {
        }
    }
}
