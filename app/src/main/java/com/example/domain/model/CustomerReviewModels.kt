package com.example.domain.model

import androidx.compose.runtime.Immutable

enum class ReviewCategory(val code: String, val label: String) {
  FOOD_QUALITY("FOOD_QUALITY", "Food Taste & Quality"),
  SERVICE_BEHAVIOUR("SERVICE_BEHAVIOUR", "Service & Behaviour"),
  PACKAGING("PACKAGING", "Packaging"),
  DELIVERY_EXPERIENCE("DELIVERY_EXPERIENCE", "Delivery Experience"),
  OVERALL_EXPERIENCE("OVERALL_EXPERIENCE", "Overall Experience"),
  GENERAL_SUGGESTION("GENERAL_SUGGESTION", "General Suggestion / Complaint"),
  ;

  companion object {
    fun fromCode(raw: String?): ReviewCategory =
      entries.firstOrNull { it.code.equals(raw, ignoreCase = true) } ?: OVERALL_EXPERIENCE
  }
}

enum class ReviewStatus(val code: String, val label: String) {
  NEW("NEW", "New"),
  UNDER_REVIEW("UNDER_REVIEW", "Under Review"),
  INSTRUCTION_ISSUED("INSTRUCTION_ISSUED", "Instruction Issued"),
  MERCHANT_RESPONDED("MERCHANT_RESPONDED", "Merchant Responded"),
  RESOLVED("RESOLVED", "Resolved"),
  CLOSED("CLOSED", "Closed"),
  ;

  companion object {
    fun fromCode(raw: String?): ReviewStatus =
      entries.firstOrNull { it.code.equals(raw, ignoreCase = true) } ?: NEW
  }
}

enum class InstructionStatus(val code: String, val label: String) {
  ISSUED("ISSUED", "Issued"),
  IN_PROGRESS("IN_PROGRESS", "In Progress"),
  COMPLETED("COMPLETED", "Completed"),
  ;

  companion object {
    fun fromCode(raw: String?): InstructionStatus =
      entries.firstOrNull { it.code.equals(raw, ignoreCase = true) } ?: ISSUED
  }
}

/**
 * Minimal merchant option for Customer private feedback submission.
 * Never exposes internal names, ratings, or review counts.
 */
@Immutable
data class ReviewableMerchant(
  val id: String,
  val publicDisplayLabel: String,
)

/**
 * Customer's own private review record.
 * Never contains Super Admin internal notes or merchant instructions.
 */
@Immutable
data class CustomerReviewItem(
  val id: String,
  val merchantId: String,
  val merchantDisplayLabel: String,
  val orderCode: String?,
  val category: ReviewCategory,
  val description: String,
  val internalExperienceScore: Int?,
  val status: ReviewStatus,
  val createdLabel: String,
  val updatedLabel: String,
)

/**
 * Super Admin summary row organized by merchant profile.
 */
@Immutable
data class AdminCustomerReviewRow(
  val id: String,
  val merchantId: String,
  val merchantName: String,
  val merchantDisplayLabel: String,
  val customerId: String,
  val customerName: String,
  val customerPhone: String,
  val customerEmail: String,
  val orderId: String?,
  val orderCode: String?,
  val category: ReviewCategory,
  val description: String,
  val internalExperienceScore: Int?,
  val status: ReviewStatus,
  val notesCount: Int,
  val instructionsCount: Int,
  val latestInstructionStatus: InstructionStatus?,
  val createdLabel: String,
  val updatedLabel: String,
)

@Immutable
data class ReviewInternalNote(
  val id: String,
  val authorEmail: String,
  val noteText: String,
  val createdLabel: String,
)

@Immutable
data class ReviewStatusHistoryEntry(
  val id: String,
  val oldStatus: String?,
  val newStatus: String,
  val changedByRole: String,
  val changedByEmail: String,
  val reason: String,
  val createdLabel: String,
)

@Immutable
data class MerchantInstructionResponse(
  val id: String,
  val responseStatus: InstructionStatus,
  val correctiveAction: String,
  val respondedByName: String,
  val createdLabel: String,
)

@Immutable
data class MerchantImprovementInstruction(
  val id: String,
  val reviewId: String?,
  val merchantId: String?,
  val instructionTitle: String,
  val instructionBody: String,
  val sharedFeedbackExcerpt: String,
  val category: ReviewCategory?,
  val orderCode: String?,
  val status: InstructionStatus,
  val issuedByEmail: String,
  val issuedLabel: String,
  val updatedLabel: String,
  val responses: List<MerchantInstructionResponse> = emptyList(),
)

@Immutable
data class AdminCustomerReviewDetail(
  val id: String,
  val merchantId: String,
  val merchantName: String,
  val merchantDisplayLabel: String,
  val customerId: String,
  val customerName: String,
  val customerPhone: String,
  val customerEmail: String,
  val orderCode: String?,
  val category: ReviewCategory,
  val description: String,
  val internalExperienceScore: Int?,
  val status: ReviewStatus,
  val createdLabel: String,
  val internalNotes: List<ReviewInternalNote> = emptyList(),
  val statusHistory: List<ReviewStatusHistoryEntry> = emptyList(),
  val instructions: List<MerchantImprovementInstruction> = emptyList(),
)
