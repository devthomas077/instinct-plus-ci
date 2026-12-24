package me.rerere.rikkahub.ui.pages.roomlink

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Button
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import me.rerere.ai.provider.Model
import me.rerere.ai.provider.ProviderSetting
import me.rerere.rikkahub.R
import me.rerere.rikkahub.data.RoomLink
import me.rerere.rikkahub.data.RoomLinkStore
import me.rerere.rikkahub.data.datastore.SettingsStore
import org.koin.compose.koinInject
import kotlin.uuid.Uuid

private val RELAY_PROVIDER_ID = Uuid.parse("7c3f1b52-0c1e-4c3e-9a3d-5b7f6a1d2e40")

/**
 * One paste, one check, then the app opens by itself for good. The link is never shown again in
 * full, never logged, and the failure text is redacted before it reaches the screen.
 *
 * Every word on this screen comes from strings.xml: values/ is the English, values-ar/ is the
 * Arabic. Nothing here is hard-coded in one language, because the first screen is the one that
 * has to read correctly in both.
 */
@Composable
fun RoomLinkPage(onConnected: () -> Unit) {
    val context = LocalContext.current
    val settingsStore = koinInject<SettingsStore>()
    val scope = rememberCoroutineScope()
    var link by remember { mutableStateOf("") }
    var busy by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }

    // Hoisted out of the click lambda: stringResource may only be read in a composable scope.
    val title = stringResource(R.string.room_link_title)
    val body = stringResource(R.string.room_link_body)
    val label = stringResource(R.string.room_link_label)
    val msgHost = stringResource(R.string.room_link_error_host)
    val msgPort = stringResource(R.string.room_link_error_port)
    val msgScheme = stringResource(R.string.room_link_error_scheme)
    val msgShape = stringResource(R.string.room_link_error_shape)
    val msgBusy = stringResource(R.string.room_link_busy)
    val msgWhere = stringResource(R.string.room_link_where)
    val msgExpired = stringResource(R.string.room_link_expired)
    val msgConnect = stringResource(R.string.room_link_connect)

    Scaffold { padding ->
        Column(
            modifier = Modifier
                .fillMaxSize()
                .padding(padding)
                .imePadding()
                .verticalScroll(rememberScrollState())
                .padding(horizontal = 24.dp, vertical = 24.dp),
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.Center,
        ) {
            // The mark, set as a wordmark: the first screen should look like this product and not
            // like a form that happens to be in it. No image asset and no new string.
            // An LTR island: in an Arabic layout the bidi algorithm flips the neutral "+" to the
            // other side and the mark reads "+I". The direction is pinned here, not in the string.
            CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Ltr) {
                Text(
                    text = "I+",
                    style = MaterialTheme.typography.displaySmall,
                    color = MaterialTheme.colorScheme.primary,
                )
            }
            Spacer(Modifier.height(16.dp))
            Text(
                text = title,
                style = MaterialTheme.typography.headlineSmall,
                textAlign = TextAlign.Center,
            )
            Spacer(Modifier.height(8.dp))
            Text(
                text = body,
                style = MaterialTheme.typography.bodyMedium,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
                textAlign = TextAlign.Center,
            )
            Spacer(Modifier.height(10.dp))
            // Where the link comes from, said on the screen. It was measured on the frame at 08:34
            // and lost in the redesign an hour later, because nothing checked that it was still
            // there. The string never left the resources; only its place on the screen did.
            Text(
                text = msgWhere,
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
                textAlign = TextAlign.Center,
            )
            Spacer(Modifier.height(18.dp))
            Surface(
                shape = RoundedCornerShape(24.dp),
                color = MaterialTheme.colorScheme.surfaceVariant.copy(alpha = 0.35f),
                modifier = Modifier.fillMaxWidth(),
            ) {
                Column(
                    modifier = Modifier.padding(16.dp),
                    verticalArrangement = Arrangement.spacedBy(12.dp),
                ) {
                OutlinedTextField(
                    value = link,
                    onValueChange = {
                        link = it
                        error = null
                    },
                    label = { Text(label) },
                    singleLine = true,
                    visualTransformation = PasswordVisualTransformation(),
                    modifier = Modifier.fillMaxWidth(),
                )
                error?.let { message ->
                    Text(message, color = MaterialTheme.colorScheme.error)
                }
                Button(
                    enabled = !busy && link.isNotBlank(),
                    onClick = {
                        busy = true
                        error = null
                        scope.launch {
                            when (RoomLink.problem(link)) {
                                "host" -> {
                                    error = msgHost
                                    busy = false
                                    return@launch
                                }
                                "port" -> {
                                    error = msgPort
                                    busy = false
                                    return@launch
                                }
                                "scheme" -> {
                                    error = msgScheme
                                    busy = false
                                    return@launch
                                }
                            }
                            val base = RoomLink.normalise(link)
                            if (base.isEmpty()) {
                                error = msgShape
                                busy = false
                                return@launch
                            }
                            val result = withContext(Dispatchers.IO) { RoomLink.check(base) }
                            if (result != RoomLink.OK) {
                                error = if (RoomLink.expired(result)) {
                                    msgExpired
                                } else {
                                    context.getString(R.string.room_link_error_failed, result)
                                }
                                busy = false
                                return@launch
                            }
                            val modelId = withContext(Dispatchers.IO) { RoomLink.firstModel(base) }
                            RoomLinkStore.save(context, base)
                            val model = Model(
                                id = Uuid.random(),
                                modelId = modelId ?: "default",
                                displayName = modelId ?: "relay",
                            )
                            settingsStore.update { settings ->
                                val provider = ProviderSetting.OpenAI(
                                    id = RELAY_PROVIDER_ID,
                                    name = "Relay",
                                    baseUrl = base.trimEnd('/'),
                                    apiKey = "",
                                    enabled = true,
                                    builtIn = true,
                                    models = listOf(model),
                                )
                                settings.copy(
                                    providers = settings.providers
                                        .filterNot { it.id == RELAY_PROVIDER_ID } + provider
                                )
                            }
                            busy = false
                            onConnected()
                        }
                    },
                    modifier = Modifier
                        .fillMaxWidth()
                        .height(52.dp),
                    shape = RoundedCornerShape(16.dp),
                ) {
                    Text(if (busy) msgBusy else msgConnect)
                }
                }
            }
        }
    }
}
