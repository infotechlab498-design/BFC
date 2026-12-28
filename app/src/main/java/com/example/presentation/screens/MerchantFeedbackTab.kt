package com.example.presentation.screens

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.AssignmentTurnedIn
import androidx.compose.material.icons.filled.Lock
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.FilterChip
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.example.domain.model.InstructionStatus
import com.example.domain.model.MerchantImprovementInstruction
import com.example.ui.theme.BfcBackground
import com.example.ui.theme.BfcBorder
import com.example.ui.theme.BfcCharcoal
import com.example.ui.theme.BfcInfoBlue
import com.example.ui.theme.BfcInfoBlueSoft
import com.example.ui.theme.BfcMutedText
import com.example.ui.theme.BfcOrange
import com.example.ui.theme.BfcOrangeSoft
import com.example.ui.theme.BfcRed
import com.example.ui.theme.BfcRedSoft
import com.example.ui.theme.BfcSuccess
import com.example.ui.theme.BfcSuccessSoft
import com.example.ui.theme.BfcWhite

@Composable
fun MerchantFeedbackTab(
  instructions: List<MerchantImprovementInstruction>,
  isLoading: Boolean,
  errorMessage: String?,
  horizontalPadding: Dp,
  onRefresh: () -> Unit,
  onRespond: (instructionId: String, status: InstructionStatus, correctiveAction: String, (Boolean) -> Unit) -> Unit,
) {
  var respondingTo by remember { mutableStateOf<MerchantImprovementInstruction?>(null) }

  LazyColumn(
    modifier = Modifier
      .fillMaxSize()
      .testTag("merchant_feedback_tab"),
    contentPadding = PaddingValues(horizontal = horizontalPadding, vertical = 8.dp),
    verticalArrangement = Arrangement.spacedBy(12.dp),
  ) {
    item {
      Surface(
        shape = RoundedCornerShape(12.dp),
        color = BfcInfoBlueSoft,
        border = BorderStroke(1.dp, BfcInfoBlue.copy(alpha = 0.35f)),
        modifier = Modifier.fillMaxWidth(),
      ) {
        Row(
          modifier = Modifier.padding(12.dp),
          horizontalArrangement = Arrangement.spacedBy(8.dp),
          verticalAlignment = Alignment.CenterVertically,
        ) {
          Icon(Icons.Filled.Lock, contentDescription = null, tint = BfcInfoBlue, modifier = Modifier.size(18.dp))
          Text(
            text = "Only improvement instructions issued to your kitchen by BFC Super Admin are displayed here.",
            style = MaterialTheme.typography.bodySmall,
            color = BfcCharcoal,
          )
        }
      }
    }

    if (!errorMessage.isNullOrBlank()) {
      item {
        Surface(shape = RoundedCornerShape(12.dp), color = BfcRedSoft, modifier = Modifier.fillMaxWidth()) {
          Text(errorMessage, style = MaterialTheme.typography.bodySmall, color = BfcRed, modifier = Modifier.padding(12.dp))
        }
      }
    }

    if (isLoading && instructions.isEmpty()) {
      item {
        Box(modifier = Modifier.fillMaxWidth().padding(24.dp), contentAlignment = Alignment.Center) {
          CircularProgressIndicator(color = BfcRed)
        }
      }
    } else if (instructions.isEmpty()) {
      item {
        EmptyRoleCard(
          icon = Icons.Filled.AssignmentTurnedIn,
          title = "No improvement instructions",
          body = "Any quality or service instructions from BFC Super Admin will appear here.",
        )
      }
    } else {
      items(instructions, key = { it.id }) { instr ->
        MerchantInstructionCard(
          instruction = instr,
          isBusy = isLoading,
          onRespondClick = { respondingTo = instr },
        )
      }
    }

    item {
      OutlinedButton(
        onClick = onRefresh,
        enabled = !isLoading,
        modifier = Modifier.fillMaxWidth().heightIn(min = 48.dp),
      ) {
        Text("Refresh Feedback", color = BfcRed, fontWeight = FontWeight.Bold)
      }
    }
  }

  respondingTo?.let { instr ->
    RespondInstructionDialog(
      instruction = instr,
      isBusy = isLoading,
      onDismiss = { respondingTo = null },
      onSubmit = { status, action ->
        onRespond(instr.id, status, action) { ok ->
          if (ok) respondingTo = null
        }
      },
    )
  }
}

@Composable
private fun MerchantInstructionCard(
  instruction: MerchantImprovementInstruction,
  isBusy: Boolean,
  onRespondClick: () -> Unit,
) {
  val statusBg = when (instruction.status) {
    InstructionStatus.COMPLETED -> BfcSuccessSoft
    InstructionStatus.IN_PROGRESS -> BfcOrangeSoft
    InstructionStatus.ISSUED -> BfcRedSoft
  }
  val statusFg = when (instruction.status) {
    InstructionStatus.COMPLETED -> BfcSuccess
    InstructionStatus.IN_PROGRESS -> BfcOrange
    InstructionStatus.ISSUED -> BfcRed
  }

  Surface(
    shape = RoundedCornerShape(16.dp),
    color = BfcWhite,
    border = BorderStroke(1.dp, BfcBorder),
    modifier = Modifier
      .fillMaxWidth()
      .testTag("merchant_instruction_card_${instruction.id}"),
  ) {
    Column(modifier = Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
      Row(
        modifier = Modifier.fillMaxWidth(),
        horizontalArrangement = Arrangement.SpaceBetween,
        verticalAlignment = Alignment.CenterVertically,
      ) {
        Text(
          text = instruction.instructionTitle,
          style = MaterialTheme.typography.titleMedium,
          color = BfcCharcoal,
          fontWeight = FontWeight.Bold,
          modifier = Modifier.weight(1f),
        )
        Surface(shape = RoundedCornerShape(8.dp), color = statusBg) {
          Text(
            text = instruction.status.label,
            style = MaterialTheme.typography.labelSmall,
            color = statusFg,
            fontWeight = FontWeight.Bold,
            modifier = Modifier.padding(horizontal = 8.dp, vertical = 4.dp),
          )
        }
      }
      Text(
        text = buildString {
          instruction.category?.let { append(it.label) }
          instruction.orderCode?.let { if (isNotEmpty()) append(" • "); append("Order #$it") }
          if (isNotEmpty()) append(" • ")
          append("Issued ${instruction.issuedLabel}")
        },
        style = MaterialTheme.typography.labelSmall,
        color = BfcMutedText,
      )
      HorizontalDivider(color = BfcBorder)
      Text(instruction.instructionBody, style = MaterialTheme.typography.bodyMedium, color = BfcCharcoal)
      if (instruction.sharedFeedbackExcerpt.isNotBlank()) {
        Surface(shape = RoundedCornerShape(10.dp), color = BfcBackground, modifier = Modifier.fillMaxWidth()) {
          Column(modifier = Modifier.padding(10.dp), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Text("Shared Customer Feedback:", style = MaterialTheme.typography.labelSmall, color = BfcMutedText, fontWeight = FontWeight.Bold)
            Text(instruction.sharedFeedbackExcerpt, style = MaterialTheme.typography.bodySmall, color = BfcCharcoal)
          }
        }
      }
      if (instruction.responses.isNotEmpty()) {
        Text("Your Responses:", style = MaterialTheme.typography.labelMedium, color = BfcCharcoal, fontWeight = FontWeight.Bold)
        instruction.responses.forEach { resp ->
          Surface(shape = RoundedCornerShape(8.dp), color = BfcSuccessSoft.copy(alpha = 0.6f), modifier = Modifier.fillMaxWidth()) {
            Column(modifier = Modifier.padding(10.dp), verticalArrangement = Arrangement.spacedBy(2.dp)) {
              Text("${resp.responseStatus.label} • ${resp.createdLabel}", style = MaterialTheme.typography.labelSmall, color = BfcSuccess, fontWeight = FontWeight.Bold)
              Text(resp.correctiveAction, style = MaterialTheme.typography.bodySmall, color = BfcCharcoal)
            }
          }
        }
      }
      Button(
        onClick = onRespondClick,
        enabled = !isBusy,
        colors = ButtonDefaults.buttonColors(containerColor = BfcRed),
        modifier = Modifier
          .fillMaxWidth()
          .heightIn(min = 48.dp)
          .testTag("respond_instruction_button_${instruction.id}"),
      ) {
        Text("Submit Response / Update Status", color = BfcWhite, fontWeight = FontWeight.Bold)
      }
    }
  }
}

@Composable
private fun RespondInstructionDialog(
  instruction: MerchantImprovementInstruction,
  isBusy: Boolean,
  onDismiss: () -> Unit,
  onSubmit: (InstructionStatus, String) -> Unit,
) {
  var nextStatus by remember {
    mutableStateOf(
      if (instruction.status == InstructionStatus.COMPLETED) InstructionStatus.COMPLETED else InstructionStatus.IN_PROGRESS,
    )
  }
  var correctiveAction by remember { mutableStateOf("") }

  AlertDialog(
    onDismissRequest = onDismiss,
    title = { Text("Respond to Instruction", fontWeight = FontWeight.Bold) },
    text = {
      Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
        Text(instruction.instructionTitle, style = MaterialTheme.typography.bodyMedium, fontWeight = FontWeight.SemiBold, color = BfcCharcoal)
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
          listOf(InstructionStatus.IN_PROGRESS, InstructionStatus.COMPLETED).forEach { st ->
            FilterChip(
              selected = nextStatus == st,
              onClick = { nextStatus = st },
              label = { Text(st.label) },
              modifier = Modifier.heightIn(min = 48.dp).testTag("response_status_${st.code.lowercase()}"),
            )
          }
        }
        OutlinedTextField(
          value = correctiveAction,
          onValueChange = { correctiveAction = it.take(3000) },
          label = { Text("Corrective Action Taken (required)") },
          placeholder = { Text("Describe the steps taken to resolve this issue…") },
          minLines = 3,
          maxLines = 6,
          modifier = Modifier.fillMaxWidth().testTag("corrective_action_input"),
        )
      }
    },
    confirmButton = {
      Button(
        enabled = !isBusy && correctiveAction.trim().length >= 5,
        onClick = { onSubmit(nextStatus, correctiveAction.trim()) },
        colors = ButtonDefaults.buttonColors(containerColor = BfcRed),
        modifier = Modifier.testTag("confirm_respond_instruction_button"),
      ) {
        Text("Submit", color = BfcWhite)
      }
    },
    dismissButton = {
      TextButton(onClick = onDismiss) { Text("Cancel") }
    },
  )
}
