package com.example.presentation.screens

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import com.example.data.supabase.OrderChatStateDto
import com.example.ui.theme.BfcBackground
import com.example.ui.theme.BfcBorder
import com.example.ui.theme.BfcCharcoal
import com.example.ui.theme.BfcMutedText
import com.example.ui.theme.BfcRed
import com.example.ui.theme.BfcRedSoft
import com.example.ui.theme.BfcWhite

/**
 * Shared rider-only active order chat dialog (Customer <-> assigned Rider while ON_THE_WAY).
 * Automatically read-only once the order leaves ON_THE_WAY (e.g. DELIVERED or CANCELLED).
 */
@Composable
fun OrderChatDialog(
  orderCode: String,
  chatState: OrderChatStateDto,
  isBusy: Boolean,
  onSend: (String) -> Unit,
  onDismiss: () -> Unit,
) {
  var draft by remember(chatState.orderId) { mutableStateOf("") }

  AlertDialog(
    onDismissRequest = onDismiss,
    title = {
      Text("Rider Chat • #$orderCode", fontWeight = FontWeight.Bold, color = BfcCharcoal)
    },
    text = {
      Column(modifier = Modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Text(
          text = if (chatState.chatOpen && chatState.canSend) {
            "Active delivery chat between customer and assigned rider only."
          } else {
            "Chat is closed (${chatState.orderStatus.replace("_", " ")}). History is preserved read-only."
          },
          style = MaterialTheme.typography.labelSmall,
          color = BfcMutedText,
        )

        Column(
          modifier = Modifier
            .fillMaxWidth()
            .heightIn(min = 120.dp, max = 260.dp)
            .clip(RoundedCornerShape(10.dp))
            .background(BfcBackground)
            .verticalScroll(rememberScrollState())
            .padding(8.dp),
          verticalArrangement = Arrangement.spacedBy(6.dp),
        ) {
          if (chatState.messages.isEmpty()) {
            Text(
              "No messages yet.",
              style = MaterialTheme.typography.bodySmall,
              color = BfcMutedText,
            )
          } else {
            chatState.messages.forEach { msg ->
              Surface(
                shape = RoundedCornerShape(10.dp),
                color = if (msg.isMine) BfcRedSoft else BfcWhite,
                border = BorderStroke(1.dp, BfcBorder),
                modifier = Modifier.fillMaxWidth(),
              ) {
                Column(modifier = Modifier.padding(8.dp), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                  Text(
                    text = "${msg.senderRole} • ${msg.sentTime}",
                    style = MaterialTheme.typography.labelSmall,
                    color = if (msg.isMine) BfcRed else BfcMutedText,
                    fontWeight = FontWeight.Bold,
                  )
                  Text(msg.body, style = MaterialTheme.typography.bodySmall, color = BfcCharcoal)
                }
              }
            }
          }
        }

        if (chatState.chatOpen && chatState.canSend) {
          OutlinedTextField(
            value = draft,
            onValueChange = { if (it.length <= 1000) draft = it },
            label = { Text("Message") },
            minLines = 2,
            maxLines = 3,
            modifier = Modifier.fillMaxWidth().testTag("order_chat_input"),
          )
        }
      }
    },
    confirmButton = {
      if (chatState.chatOpen && chatState.canSend) {
        Button(
          onClick = {
            val text = draft.trim()
            if (text.isNotEmpty()) {
              draft = ""
              onSend(text)
            }
          },
          enabled = draft.trim().isNotEmpty() && !isBusy,
          colors = ButtonDefaults.buttonColors(containerColor = BfcRed),
          modifier = Modifier.height(48.dp).testTag("order_chat_send_btn"),
        ) {
          Text("Send", color = BfcWhite, fontWeight = FontWeight.Bold)
        }
      }
    },
    dismissButton = {
      TextButton(onClick = onDismiss) { Text("Close") }
    },
  )
}
