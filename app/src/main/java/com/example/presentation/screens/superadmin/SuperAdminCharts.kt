package com.example.presentation.screens.superadmin

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import com.example.data.supabase.AdminTrendPointDto
import com.example.data.supabase.formatPkrLong
import com.example.ui.theme.BfcBorder
import com.example.ui.theme.BfcCharcoal
import com.example.ui.theme.BfcMutedText
import com.example.ui.theme.BfcRed
import com.example.ui.theme.BfcSuccess
import com.example.ui.theme.BfcWhite

@Composable
fun AdminSalesProfitChart(
  trends: List<AdminTrendPointDto>,
  modifier: Modifier = Modifier,
) {
  val maxGmv = trends.maxOfOrNull { it.gmvPkr }?.coerceAtLeast(1L) ?: 1L
  val maxProfit = trends.maxOfOrNull { kotlin.math.abs(it.profitPkr) }?.coerceAtLeast(1L) ?: 1L
  val hasData = trends.any { it.gmvPkr > 0L || it.profitPkr != 0L }

  Surface(
    shape = RoundedCornerShape(16.dp),
    color = BfcWhite,
    border = BorderStroke(1.dp, BfcBorder),
    modifier = modifier.fillMaxWidth(),
  ) {
    Column(modifier = Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
      Row(
        modifier = Modifier.fillMaxWidth(),
        horizontalArrangement = Arrangement.SpaceBetween,
        verticalAlignment = Alignment.CenterVertically,
      ) {
        Text("GMV & Profit Trend", style = MaterialTheme.typography.titleMedium, color = BfcCharcoal, fontWeight = FontWeight.Bold)
        Row(horizontalArrangement = Arrangement.spacedBy(10.dp), verticalAlignment = Alignment.CenterVertically) {
          LegendDot(color = BfcRed.copy(alpha = 0.7f), label = "GMV")
          LegendDot(color = BfcSuccess, label = "Profit")
        }
      }

      if (!hasData) {
        EmptyChartPlaceholder("No completed sales recorded in this date window.")
      } else {
        Canvas(modifier = Modifier.fillMaxWidth().height(156.dp)) {
          val n = trends.size.coerceAtLeast(1)
          val stepX = size.width / n
          val barW = (stepX * 0.56f).coerceIn(4f, 36f)
          val baseline = size.height - 12f
          val chartH = baseline - 12f

          // Subtle horizontal gridlines
          for (i in 0..3) {
            val y = baseline - (chartH * i / 3f)
            drawLine(
              color = Color(0xFFECECEC),
              start = Offset(0f, y),
              end = Offset(size.width, y),
              strokeWidth = 1.5f,
            )
          }

          // GMV bars
          trends.forEachIndexed { idx, pt ->
            val ratio = (pt.gmvPkr.toFloat() / maxGmv.toFloat()).coerceIn(0f, 1f)
            val h = chartH * ratio
            val x = (idx * stepX) + (stepX - barW) / 2f
            drawRoundRect(
              color = BfcRed.copy(alpha = 0.28f),
              topLeft = Offset(x, baseline - h),
              size = Size(barW, h.coerceAtLeast(2f)),
              cornerRadius = CornerRadius(6f, 6f),
            )
          }

          // Net profit line
          val profitPath = Path()
          trends.forEachIndexed { idx, pt ->
            val ratio = (pt.profitPkr.toFloat() / maxProfit.toFloat()).coerceIn(0f, 1f)
            val x = (idx * stepX) + stepX / 2f
            val y = baseline - (chartH * ratio)
            if (idx == 0) profitPath.moveTo(x, y) else profitPath.lineTo(x, y)
          }
          drawPath(
            path = profitPath,
            color = BfcSuccess,
            style = Stroke(width = 4.5f, cap = StrokeCap.Round),
          )
        }
        Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
          Text(trends.firstOrNull()?.label.orEmpty(), style = MaterialTheme.typography.labelSmall, color = BfcMutedText)
          Text("Peak GMV: ${formatPkrLong(maxGmv)}", style = MaterialTheme.typography.labelSmall, color = BfcMutedText)
          Text(trends.lastOrNull()?.label.orEmpty(), style = MaterialTheme.typography.labelSmall, color = BfcMutedText)
        }
      }
    }
  }
}

@Composable
fun AdminOrdersBarChart(
  trends: List<AdminTrendPointDto>,
  modifier: Modifier = Modifier,
) {
  val maxOrders = trends.maxOfOrNull { it.orders }?.coerceAtLeast(1) ?: 1
  val hasData = trends.any { it.orders > 0 }

  Surface(
    shape = RoundedCornerShape(16.dp),
    color = BfcWhite,
    border = BorderStroke(1.dp, BfcBorder),
    modifier = modifier.fillMaxWidth(),
  ) {
    Column(modifier = Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
      Row(
        modifier = Modifier.fillMaxWidth(),
        horizontalArrangement = Arrangement.SpaceBetween,
        verticalAlignment = Alignment.CenterVertically,
      ) {
        Text("Orders Overview", style = MaterialTheme.typography.titleMedium, color = BfcCharcoal, fontWeight = FontWeight.Bold)
        Text("Peak: $maxOrders/day", style = MaterialTheme.typography.labelSmall, color = BfcMutedText)
      }

      if (!hasData) {
        EmptyChartPlaceholder("No orders placed in this date window.")
      } else {
        Canvas(modifier = Modifier.fillMaxWidth().height(128.dp)) {
          val n = trends.size.coerceAtLeast(1)
          val stepX = size.width / n
          val barW = (stepX * 0.52f).coerceIn(4f, 34f)
          val baseline = size.height - 8f
          val chartH = baseline - 8f

          trends.forEachIndexed { idx, pt ->
            val ratio = (pt.orders.toFloat() / maxOrders.toFloat()).coerceIn(0f, 1f)
            val h = chartH * ratio
            val x = (idx * stepX) + (stepX - barW) / 2f
            drawRoundRect(
              color = if (pt.orders == maxOrders) BfcRed else BfcCharcoal.copy(alpha = 0.72f),
              topLeft = Offset(x, baseline - h),
              size = Size(barW, h.coerceAtLeast(2f)),
              cornerRadius = CornerRadius(6f, 6f),
            )
          }
        }
        Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
          Text(trends.firstOrNull()?.label.orEmpty(), style = MaterialTheme.typography.labelSmall, color = BfcMutedText)
          Text(trends.lastOrNull()?.label.orEmpty(), style = MaterialTheme.typography.labelSmall, color = BfcMutedText)
        }
      }
    }
  }
}

@Composable
private fun LegendDot(color: Color, label: String) {
  Row(horizontalArrangement = Arrangement.spacedBy(4.dp), verticalAlignment = Alignment.CenterVertically) {
    Box(modifier = Modifier.size(8.dp).clip(CircleShape).background(color))
    Text(label, style = MaterialTheme.typography.labelSmall, color = BfcMutedText)
  }
}

@Composable
private fun EmptyChartPlaceholder(message: String) {
  Box(
    modifier = Modifier
      .fillMaxWidth()
      .height(110.dp)
      .clip(RoundedCornerShape(12.dp))
      .background(Color(0xFFF7F7F7)),
    contentAlignment = Alignment.Center,
  ) {
    Text(message, style = MaterialTheme.typography.bodySmall, color = BfcMutedText)
  }
}
