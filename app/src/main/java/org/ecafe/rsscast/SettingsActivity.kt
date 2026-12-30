package org.ecafe.rsscast

import android.app.Activity
import android.app.AlertDialog
import android.content.Intent
import android.os.Bundle
import android.text.Editable
import android.text.InputType
import android.text.TextWatcher
import android.view.View
import android.view.WindowManager
import android.widget.EditText
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.Switch

/** The server's address and token, entered once or taken from a setup link, and a few choices. */
class SettingsActivity : Activity() {
    override fun onCreate(state: Bundle?) {
        super.onCreate(state)
        window.addFlags(WindowManager.LayoutParams.FLAG_SECURE) // the token stays out of screenshots and the app switcher
        val s = app.settings
        fun field(hint: String, type: Int) = EditText(this).apply {
            this.hint = hint; contentDescription = hint; inputType = InputType.TYPE_CLASS_TEXT or type or InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS; textSize = 16f
            importantForAutofill = View.IMPORTANT_FOR_AUTOFILL_NO; isSaveEnabled = false
        }
        val address = field("Server address or setup link", InputType.TYPE_TEXT_VARIATION_URI).apply { setText(s.server) }
        // The saved token is never shown again; leaving this empty keeps it.
        val token = field(if (s.token == null) "App token" else "App token (saved)", InputType.TYPE_TEXT_VARIATION_PASSWORD)
        val problem = label(14f, R.color.text).apply { visibility = View.GONE; setPadding(0, dp(8), 0, dp(8)) }
        fun save(): Boolean {
            val wrong = s.connectTo(address.text.toString(), token.text.toString().ifBlank { s.token.orEmpty() })
            problem.text = wrong; problem.visibility = if (wrong == null) View.GONE else View.VISIBLE
            if (wrong == null) { app.library.trouble = null; app.schedule.regularly(); app.schedule.now() }
            return wrong == null
        }
        // Whoever made the link chose the server, so nothing is kept until you've seen which one.
        fun offer(link: Pair<String, String>, then: () -> Unit) {
            val server = Settings.address(link.first)
            if (server == null) { problem.text = "That setup link has no usable https:// address."; problem.visibility = View.VISIBLE; intent.data = null; return }
            AlertDialog.Builder(this).setTitle("Connect to this server?")
                .setMessage("$server\n\nYour queue will come from here, and it will be told what you finish and skip." + if (s.server != null && s.server != server) "\n\nIt replaces ${s.server}." else "")
                .setPositiveButton("Connect") { _, _ -> intent.data = null; address.setText(server); token.setText(link.second); if (save()) then() }
                .setNegativeButton("Cancel") { _, _ -> intent.data = null }.setCancelable(false).show()
        }
        address.addTextChangedListener(object : TextWatcher {
            override fun beforeTextChanged(t: CharSequence, a: Int, b: Int, c: Int) {}
            override fun onTextChanged(t: CharSequence, a: Int, b: Int, c: Int) {}
            override fun afterTextChanged(t: Editable) {
                val link = Settings.link(t.toString()) ?: return
                // Typed by hand it matches long before it's complete; a pasted one has both parts.
                if (link.first.isEmpty() || link.second.isEmpty()) return
                address.setText(s.server); offer(link) { finish() }
            }
        })
        setContentView(ScrollView(this).apply {
            fitsSystemWindows = true
            addView(LinearLayout(context).apply {
                orientation = LinearLayout.VERTICAL; setPadding(dp(20), dp(12), dp(20), dp(24))
                fun gap(v: View) = addView(v, LinearLayout.LayoutParams(-1, -2).apply { topMargin = dp(12) })
                addView(label(26f, bold = true).apply { text = "Settings" })
                gap(address); gap(token); addView(problem)
                gap(button("Save", main = true) {
                    if (save()) finish()
                })
                gap(Switch(context).apply {
                    text = "Download over mobile data"; textSize = 16f; isChecked = s.mobileData; minHeight = dp(48)
                    setOnCheckedChangeListener { _, on -> s.mobileData = on; if (s.ready) { app.schedule.regularly(); app.schedule.now() } }
                })
                gap(button("Send the walk log") {
                    startActivity(Intent.createChooser(Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT, app.log.read().takeLast(100_000)), "Send the walk log"))
                })
                gap(label(13f, R.color.dim).apply { text = "Version ${packageManager.getPackageInfo(packageName, 0).versionName}" })
            })
        })
        intent.data?.let { Settings.link(it.toString()) }?.let { link ->
            offer(link) { startActivity(Intent(this, QueueActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP)); finish() }
        }
    }
}
