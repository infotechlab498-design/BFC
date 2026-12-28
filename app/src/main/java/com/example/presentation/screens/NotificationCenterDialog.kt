package com.example.presentation.screens

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.DoneAll
import androidx.compose.material.icons.filled.Notifications
import androidx.compose.material.icons.filled.NotificationsActive
import androidx.compose.material.icons.filled.Warning
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.FilterChip
import androidx.compose.material3.FilterChipDefaults
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import com.example.domain.model.AppNotification

private val UrgentCrimson = Color(0xFFB3261E)
private val UrgentBg = Color(0xFFFFEDE9)
private val HighAmber = Color(0xFF9A5000)
private val HighBg = Color(0xFFFFF3E0)

@Composable
fun NotificationCenterDialog(
  title: String = "Notification Center",
  notifications: List<AppNotification>,
  unreadCount: Int,
  urgentCount: Int = 0,
  selectedCategory: String = "ALL",
  unreadOnly: Boolean = false,
  isLoading: Boolean = false,
  isSuperAdmin: Boolean = false,
  unacknowledgedOrdersCount: Int = 0,
  availabilityHoldsCount: Int = 0,
  awaitingPaymentCount: Int = 0,
  awaitingApprovalCount: Int = 0,
  onSelectCategory: (String) -> Unit,
  onToggleUnreadOnly: (Boolean) -> Unit,
  onMarkAllRead: () -> Unit,
  onRunEscalationCheck: (() -> Unit)? = null,
  onNotificationClick: (AppNotification) -> Unit,
  onDismiss: () -> Unit,
) {
  val categories = listOf("ALL" to "All", "ORDER" to "Orders", "ALERT" to "Alerts", "SYSTEM" to "System")

  Dialog(
    onDismissRequest = onDismiss,
    properties = DialogProperties(usePlatformDefaultWidth = false),
  ) {
    Surface(
      modifier = Modifier
        .fillMaxWidth(0.95f)
        .heightIn(min = 320.dp, max = 660.dp)
        .testTag("notification_center_dialog"),
      shape = RoundedCornerShape(24.dp),
      color = MaterialTheme.colorScheme.surface,
      tonalElevation = 6.dp,
    ) {
      Column(modifier = Modifier.padding(16.dp)) {
        Row(
          modifier = Modifier.fillMaxWidth(),
          verticalAlignment = Alignment.CenterVertically,
          horizontalArrangement = Arrangement.SpaceBetween,
        ) {
          Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.weight(1f)) {
            Box(
              modifier = Modifier
                .size(40.dp)
                .clip(CircleShape)
                .background(
                  if (urgentCount > 0) UrgentBg else MaterialTheme.colorScheme.primaryContainer
                ),
              contentAlignment = Alignment.Center,
            ) {
              Icon(
                imageVector = if (urgentCount > 0) Icons.Filled.NotificationsActive else Icons.Filled.Notifications,
                contentDescription = title,
                tint = if (urgentCount > 0) UrgentCrimson else MaterialTheme.colorScheme.primary,
              )
            }
            Spacer(modifier = Modifier.width(10.dp))
            Column {
              Text(
                text = title,
                style = MaterialTheme.typography.titleMedium,
                fontWeight = FontWeight.Bold,
              )
              Text(
                text = buildString {
                  append("$unreadCount unread")
                  if (urgentCount > 0) append(" • $urgentCount urgent")
                },
                style = MaterialTheme.typography.labelMedium,
                color = if (urgentCount > 0) UrgentCrimson else MaterialTheme.colorScheme.onSurfaceVariant,
              )
            }
          }
          IconButton(
            onClick = onDismiss,
            modifier = Modifier.testTag("close_notification_center_button"),
          ) {
            Icon(Icons.Filled.Close, contentDescription = "Close notifications")
          }
        }

        if (isSuperAdmin) {
          Spacer(modifier = Modifier.height(10.dp))
          Card(
            colors = CardDefaults.cardColors(
              containerColor = if (unacknowledgedOrdersCount > 0 || availabilityHoldsCount > 0) {
                UrgentBg
              } else {
                MaterialTheme.colorScheme.surfaceVariant.copy(alpha = 0.5f)
              }
            ),
            shape = RoundedCornerShape(14.dp),
            modifier = Modifier.fillMaxWidth(),
          ) {
            Column(modifier = Modifier.padding(12.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
              Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.SpaceBetween,
              ) {
                AdminMetricPill("Awaiting Pay", awaitingPaymentCount, false)
                AdminMetricPill("Approve", awaitingApprovalCount, awaitingApprovalCount > 0)
                AdminMetricPill("Unack >5m", unacknowledgedOrdersCount, unacknowledgedOrdersCount > 0)
                AdminMetricPill("Holds", availabilityHoldsCount, availabilityHoldsCount > 0)
              }
              if (onRunEscalationCheck != null) {
                OutlinedButton(
                  onClick = onRunEscalationCheck,
                  modifier = Modifier
                    .fillMaxWidth()
                    .heightIn(min = 48.dp)
                    .testTag("check_unack_orders_button"),
                  contentPadding = PaddingValues(horizontal = 12.dp, vertical = 8.dp),
                ) {
                  Icon(Icons.Filled.Warning, contentDescription = null, modifier = Modifier.size(18.dp))
                  Spacer(modifier = Modifier.width(6.dp))
                  Text("Check Unacknowledged Kitchen Orders (5m)")
                }
              }
            }
          }
        }

        Spacer(modifier = Modifier.height(10.dp))
        LazyRow(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
          items(categories) { (key, label) ->
            FilterChip(
              selected = selectedCategory.equals(key, ignoreCase = true),
              onClick = { onSelectCategory(key) },
              label = { Text(label) },
              modifier = Modifier
                .heightIn(min = 48.dp)
                .testTag("notif_filter_$key"),
              colors = FilterChipDefaults.filterChipColors(
                selectedContainerColor = MaterialTheme.colorScheme.primaryContainer,
              ),
            )
          }
          item {
            FilterChip(
              selected = unreadOnly,
              onClick = { onToggleUnreadOnly(!unreadOnly) },
              label = { Text("Unread Only") },
              modifier = Modifier
                .heightIn(min = 48.dp)
                .testTag("notif_filter_unread"),
            )
          }
        }

        Row(
          modifier = Modifier.fillMaxWidth(),
          horizontalArrangement = Arrangement.End,
        ) {
          TextButton(
            onClick = onMarkAllRead,
            enabled = unreadCount > 0 && !isLoading,
            modifier = Modifier
              .heightIn(min = 48.dp)
              .testTag("mark_all_notifications_read_button"),
          ) {
            Icon(Icons.Filled.DoneAll, contentDescription = null, modifier = Modifier.size(18.dp))
            Spacer(modifier = Modifier.width(6.dp))
            Text("Mark All Read")
          }
        }

        if (isLoading && notifications.isEmpty()) {
          Box(
            modifier = Modifier
              .fillMaxWidth()
              .height(180.dp),
            contentAlignment = Alignment.Center,
          ) {
            CircularProgressIndicator()
          }
        } else if (notifications.isEmpty()) {
          Box(
            modifier = Modifier
              .fillMaxWidth()
              .height(180.dp),
            contentAlignment = Alignment.Center,
          ) {
            Column(horizontalAlignment = Alignment.CenterHorizontally) {
              Icon(
                Icons.Filled.Notifications,
                contentDescription = null,
                tint = MaterialTheme.colorScheme.onSurfaceVariant,
                modifier = Modifier.size(36.dp),
              )
              Spacer(modifier = Modifier.height(8.dp))
              Text(
                text = "You're all caught up",
                style = MaterialTheme.typography.titleSmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
              )
              Text(
                text = if (unreadOnly) "No unread notifications in this category." else "No notifications yet.",
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
              )
            }
          }
        } else {
          LazyColumn(
            modifier = Modifier
              .fillMaxWidth()
              .weight(1f, fill = false),
            verticalArrangement = Arrangement.spacedBy(8.dp),
          ) {
            items(notifications, key = { it.id }) { notif ->
              NotificationCenterItemCard(
                notification = notif,
                onClick = { onNotificationClick(notif) },
              )
            }
          }
        }

        Spacer(modifier = Modifier.height(12.dp))
        Button(
          onClick = onDismiss,
          modifier = Modifier
            .fillMaxWidth()
            .heightIn(min = 48.dp)
            .testTag("done_notification_center_button"),
          colors = ButtonDefaults.buttonColors(containerColor = MaterialTheme.colorScheme.primary),
        ) {
          Text("Done")
        }
      }
    }
  }
}

@Composable
private fun AdminMetricPill(label: String, count: Int, highlight: Boolean) {
  Column(horizontalAlignment = Alignment.CenterHorizontally) {
    Text(
      text = count.toString(),
      style = MaterialTheme.typography.titleSmall,
      fontWeight = FontWeight.Bold,
      color = if (highlight) UrgentCrimson else MaterialTheme.colorScheme.onSurface,
    )
    Text(
      text = label,
      style = MaterialTheme.typography.labelSmall,
      color = MaterialTheme.colorScheme.onSurfaceVariant,
    )
  }
}

@Composable
private fun NotificationCenterItemCard(
  notification: AppNotification,
  onClick: () -> Unit,
) {
  val isUrgent = notification.priority.equals("URGENT", ignoreCase = true)
  val isHigh = notification.priority.equals("HIGH", ignoreCase = true)
  val container = when {
    notification.isUnread && isUrgent -> UrgentBg
    notification.isUnread && isHigh -> HighBg
    notification.isUnread -> MaterialTheme.colorScheme.primaryContainer.copy(alpha = 0.45f)
    else -> MaterialTheme.colorScheme.surfaceVariant.copy(alpha = 0.35f)
  }
  val borderColor = when {
    isUrgent -> UrgentCrimson.copy(alpha = 0.5f)
    isHigh -> HighAmber.copy(alpha = 0.35f)
    notification.isUnread -> MaterialTheme.colorScheme.primary.copy(alpha = 0.3f)
    else -> Color.Transparent
  }

  Card(
    colors = CardDefaults.cardColors(containerColor = container),
    shape = RoundedCornerShape(14.dp),
    modifier = Modifier
      .fillMaxWidth()
      .heightIn(min = 48.dp)
      .border(1.dp, borderColor, RoundedCornerShape(14.dp))
      .clickable(onClick = onClick)
      .testTag("notification_item_${notification.id}"),
  ) {
    Column(
      modifier = Modifier.padding(12.dp),
      verticalArrangement = Arrangement.spacedBy(4.dp),
    ) {
      Row(
        modifier = Modifier.fillMaxWidth(),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.SpaceBetween,
      ) {
        Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.weight(1f)) {
          if (notification.isUnread) {
            Box(
              modifier = Modifier
                .size(8.dp)
                .clip(CircleShape)
                .background(if (isUrgent) UrgentCrimson else MaterialTheme.colorScheme.primary)
            )
            Spacer(modifier = Modifier.width(6.dp))
          }
          Text(
            text = notification.title,
            style = MaterialTheme.typography.labelLarge,
            fontWeight = FontWeight.Bold,
            maxLines = 2,
            overflow = TextOverflow.Ellipsis,
          )
        }
        Spacer(modifier = Modifier.width(6.dp))
        Text(
          text = notification.priority.uppercase(),
          style = MaterialTheme.typography.labelSmall,
          fontWeight = FontWeight.Bold,
          color = when {
            isUrgent -> UrgentCrimson
            isHigh -> HighAmber
            else -> MaterialTheme.colorScheme.onSurfaceVariant
          },
        )
      }
      Text(
        text = notification.body,
        style = MaterialTheme.typography.bodySmall,
        color = MaterialTheme.colorScheme.onSurface,
      )
      Row(
        modifier = Modifier.fillMaxWidth(),
        horizontalArrangement = Arrangement.SpaceBetween,
      ) {
        Text(
          text = notification.timeAgo,
          style = MaterialTheme.typography.labelSmall,
          color = MaterialTheme.colorScheme.onSurfaceVariant,
        )
        if (!notification.actionOrderCode.isNullOrBlank()) {
          Text(
            text = "${notification.actionOrderCode} • Tap to view",
            style = MaterialTheme.typography.labelSmall,
            fontWeight = FontWeight.SemiBold,
            color = MaterialTheme.colorScheme.primary,
          )
        }
      }
    }
  }
}
