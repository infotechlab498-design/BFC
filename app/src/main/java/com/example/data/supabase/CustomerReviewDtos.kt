package com.example.data.supabase

import com.example.domain.model.AdminCustomerReviewDetail
import com.example.domain.model.AdminCustomerReviewRow
import com.example.domain.model.CustomerReviewItem
import com.example.domain.model.InstructionStatus
import com.example.domain.model.MerchantImprovementInstruction
import com.example.domain.model.MerchantInstructionResponse
import com.example.domain.model.ReviewCategory
import com.example.domain.model.ReviewInternalNote
import com.example.domain.model.ReviewStatus
import com.example.domain.model.ReviewStatusHistoryEntry
import com.example.domain.model.ReviewableMerchant
import com.squareup.moshi.Json

data class ReviewableMerchantDto(
  val id: String = "",
  @Json(name = "public_display_label") val publicDisplayLabel: String = "",
)

fun ReviewableMerchantDto.toDomain(): ReviewableMerchant = ReviewableMerchant(
  id = id,
  publicDisplayLabel = publicDisplayLabel,
)

data class RpcSubmitCustomerReviewRequest(
  @Json(name = "p_merchant_id") val merchantId: String,
  @Json(name = "p_category") val category: String,
  @Json(name = "p_description") val description: String,
  @Json(name = "p_order_id") val orderId: String? = null,
  @Json(name = "p_internal_score") val internalScore: Int? = null,
)

data class CustomerReviewItemDto(
  val id: String = "",
  @Json(name = "merchant_id") val merchantId: String = "",
  @Json(name = "merchant_display_label") val merchantDisplayLabel: String = "",
  @Json(name = "order_code") val orderCode: String? = null,
  val category: String = "OVERALL_EXPERIENCE",
  val description: String = "",
  @Json(name = "internal_experience_score") val internalExperienceScore: Int? = null,
  val status: String = "NEW",
  @Json(name = "created_label") val createdLabel: String = "",
  @Json(name = "updated_label") val updatedLabel: String = "",
)

fun CustomerReviewItemDto.toDomain(): CustomerReviewItem = CustomerReviewItem(
  id = id,
  merchantId = merchantId,
  merchantDisplayLabel = merchantDisplayLabel,
  orderCode = orderCode?.takeIf { it.isNotBlank() },
  category = ReviewCategory.fromCode(category),
  description = description,
  internalExperienceScore = internalExperienceScore,
  status = ReviewStatus.fromCode(status),
  createdLabel = createdLabel,
  updatedLabel = updatedLabel,
)

data class RpcAdminListReviewsRequest(
  @Json(name = "p_merchant_id") val merchantId: String? = null,
  @Json(name = "p_category") val category: String? = null,
  @Json(name = "p_status") val status: String? = null,
  @Json(name = "p_start") val startIso: String? = null,
  @Json(name = "p_end") val endIso: String? = null,
  @Json(name = "p_limit") val limit: Int = 60,
  @Json(name = "p_offset") val offset: Int = 0,
)

data class AdminCustomerReviewRowDto(
  val id: String = "",
  @Json(name = "merchant_id") val merchantId: String = "",
  @Json(name = "merchant_name") val merchantName: String = "",
  @Json(name = "merchant_display_label") val merchantDisplayLabel: String = "",
  @Json(name = "customer_id") val customerId: String = "",
  @Json(name = "customer_name") val customerName: String = "Customer",
  @Json(name = "customer_phone") val customerPhone: String = "",
  @Json(name = "customer_email") val customerEmail: String = "",
  @Json(name = "order_id") val orderId: String? = null,
  @Json(name = "order_code") val orderCode: String? = null,
  val category: String = "OVERALL_EXPERIENCE",
  val description: String = "",
  @Json(name = "internal_experience_score") val internalExperienceScore: Int? = null,
  val status: String = "NEW",
  @Json(name = "notes_count") val notesCount: Int = 0,
  @Json(name = "instructions_count") val instructionsCount: Int = 0,
  @Json(name = "latest_instruction_status") val latestInstructionStatus: String? = null,
  @Json(name = "created_label") val createdLabel: String = "",
  @Json(name = "updated_label") val updatedLabel: String = "",
)

fun AdminCustomerReviewRowDto.toDomain(): AdminCustomerReviewRow = AdminCustomerReviewRow(
  id = id,
  merchantId = merchantId,
  merchantName = merchantName,
  merchantDisplayLabel = merchantDisplayLabel,
  customerId = customerId,
  customerName = customerName,
  customerPhone = customerPhone,
  customerEmail = customerEmail,
  orderId = orderId?.takeIf { it.isNotBlank() },
  orderCode = orderCode?.takeIf { it.isNotBlank() },
  category = ReviewCategory.fromCode(category),
  description = description,
  internalExperienceScore = internalExperienceScore,
  status = ReviewStatus.fromCode(status),
  notesCount = notesCount,
  instructionsCount = instructionsCount,
  latestInstructionStatus = latestInstructionStatus?.takeIf { it.isNotBlank() }?.let { InstructionStatus.fromCode(it) },
  createdLabel = createdLabel,
  updatedLabel = updatedLabel,
)

data class RpcReviewIdRequest(
  @Json(name = "p_review_id") val reviewId: String,
)

data class RpcAdminUpdateReviewStatusRequest(
  @Json(name = "p_review_id") val reviewId: String,
  @Json(name = "p_new_status") val newStatus: String,
  @Json(name = "p_reason") val reason: String,
)

data class RpcAdminAddReviewNoteRequest(
  @Json(name = "p_review_id") val reviewId: String,
  @Json(name = "p_note_text") val noteText: String,
)

data class RpcAdminIssueMerchantInstructionRequest(
  @Json(name = "p_review_id") val reviewId: String,
  @Json(name = "p_title") val title: String,
  @Json(name = "p_body") val body: String,
  @Json(name = "p_shared_feedback_excerpt") val sharedFeedbackExcerpt: String = "",
)

data class RpcMerchantRespondInstructionRequest(
  @Json(name = "p_instruction_id") val instructionId: String,
  @Json(name = "p_status") val status: String,
  @Json(name = "p_corrective_action") val correctiveAction: String,
)

data class ReviewInternalNoteDto(
  val id: String = "",
  @Json(name = "author_email") val authorEmail: String = "",
  @Json(name = "note_text") val noteText: String = "",
  @Json(name = "created_label") val createdLabel: String = "",
)

data class ReviewStatusHistoryDto(
  val id: String = "",
  @Json(name = "old_status") val oldStatus: String? = null,
  @Json(name = "new_status") val newStatus: String = "",
  @Json(name = "changed_by_role") val changedByRole: String = "",
  @Json(name = "changed_by_email") val changedByEmail: String = "",
  val reason: String = "",
  @Json(name = "created_label") val createdLabel: String = "",
)

data class MerchantInstructionResponseDto(
  val id: String = "",
  @Json(name = "response_status") val responseStatus: String = "IN_PROGRESS",
  @Json(name = "corrective_action") val correctiveAction: String = "",
  @Json(name = "responded_by_name") val respondedByName: String = "Merchant",
  @Json(name = "created_label") val createdLabel: String = "",
)

data class MerchantImprovementInstructionDto(
  val id: String = "",
  @Json(name = "review_id") val reviewId: String? = null,
  @Json(name = "merchant_id") val merchantId: String? = null,
  @Json(name = "instruction_title") val instructionTitle: String = "",
  @Json(name = "instruction_body") val instructionBody: String = "",
  @Json(name = "shared_feedback_excerpt") val sharedFeedbackExcerpt: String = "",
  val category: String? = null,
  @Json(name = "order_code") val orderCode: String? = null,
  val status: String = "ISSUED",
  @Json(name = "issued_by_email") val issuedByEmail: String = "",
  @Json(name = "issued_label") val issuedLabel: String = "",
  @Json(name = "updated_label") val updatedLabel: String = "",
  val responses: List<MerchantInstructionResponseDto> = emptyList(),
)

fun MerchantImprovementInstructionDto.toDomain(): MerchantImprovementInstruction =
  MerchantImprovementInstruction(
    id = id,
    reviewId = reviewId?.takeIf { it.isNotBlank() },
    merchantId = merchantId?.takeIf { it.isNotBlank() },
    instructionTitle = instructionTitle,
    instructionBody = instructionBody,
    sharedFeedbackExcerpt = sharedFeedbackExcerpt,
    category = category?.takeIf { it.isNotBlank() }?.let { ReviewCategory.fromCode(it) },
    orderCode = orderCode?.takeIf { it.isNotBlank() },
    status = InstructionStatus.fromCode(status),
    issuedByEmail = issuedByEmail,
    issuedLabel = issuedLabel,
    updatedLabel = updatedLabel,
    responses = responses.map {
      MerchantInstructionResponse(
        id = it.id,
        responseStatus = InstructionStatus.fromCode(it.responseStatus),
        correctiveAction = it.correctiveAction,
        respondedByName = it.respondedByName,
        createdLabel = it.createdLabel,
      )
    },
  )

data class AdminCustomerReviewDetailDto(
  val id: String = "",
  @Json(name = "merchant_id") val merchantId: String = "",
  @Json(name = "merchant_name") val merchantName: String = "",
  @Json(name = "merchant_display_label") val merchantDisplayLabel: String = "",
  @Json(name = "customer_id") val customerId: String = "",
  @Json(name = "customer_name") val customerName: String = "Customer",
  @Json(name = "customer_phone") val customerPhone: String = "",
  @Json(name = "customer_email") val customerEmail: String = "",
  @Json(name = "order_code") val orderCode: String? = null,
  val category: String = "OVERALL_EXPERIENCE",
  val description: String = "",
  @Json(name = "internal_experience_score") val internalExperienceScore: Int? = null,
  val status: String = "NEW",
  @Json(name = "created_label") val createdLabel: String = "",
  @Json(name = "internal_notes") val internalNotes: List<ReviewInternalNoteDto> = emptyList(),
  @Json(name = "status_history") val statusHistory: List<ReviewStatusHistoryDto> = emptyList(),
  val instructions: List<MerchantImprovementInstructionDto> = emptyList(),
)

fun AdminCustomerReviewDetailDto.toDomain(): AdminCustomerReviewDetail = AdminCustomerReviewDetail(
  id = id,
  merchantId = merchantId,
  merchantName = merchantName,
  merchantDisplayLabel = merchantDisplayLabel,
  customerId = customerId,
  customerName = customerName,
  customerPhone = customerPhone,
  customerEmail = customerEmail,
  orderCode = orderCode?.takeIf { it.isNotBlank() },
  category = ReviewCategory.fromCode(category),
  description = description,
  internalExperienceScore = internalExperienceScore,
  status = ReviewStatus.fromCode(status),
  createdLabel = createdLabel,
  internalNotes = internalNotes.map {
    ReviewInternalNote(
      id = it.id,
      authorEmail = it.authorEmail,
      noteText = it.noteText,
      createdLabel = it.createdLabel,
    )
  },
  statusHistory = statusHistory.map {
    ReviewStatusHistoryEntry(
      id = it.id,
      oldStatus = it.oldStatus,
      newStatus = it.newStatus,
      changedByRole = it.changedByRole,
      changedByEmail = it.changedByEmail,
      reason = it.reason,
      createdLabel = it.createdLabel,
    )
  },
  instructions = instructions.map { it.toDomain() },
)
