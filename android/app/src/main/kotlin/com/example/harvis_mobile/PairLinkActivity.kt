package com.example.harvis_mobile

import android.app.Activity
import android.content.Intent
import android.os.Bundle

/**
 * Invisible trampoline for `harvis://pair?...` and `opencode://pair?...` links.
 *
 * It is excluded from Recents and finishes immediately, so deep links never leave
 * a separate empty task/card behind. It forwards the URI into MainActivity with
 * SINGLE_TOP|CLEAR_TOP so the existing app task is reused and onNewIntent fires.
 */
class PairLinkActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val uri = intent?.data
        if (uri != null) {
            val target = Intent(this, MainActivity::class.java).apply {
                action = Intent.ACTION_VIEW
                data = uri
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP)
            }
            startActivity(target)
        }
        finish()
    }
}
