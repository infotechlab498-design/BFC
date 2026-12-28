package com.example.presentation.components

import androidx.annotation.DrawableRes
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.size
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalInspectionMode
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.text.font.FontStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.TextUnit
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.foundation.layout.Box
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.draw.alpha
import coil.compose.AsyncImage
import coil.request.CachePolicy
import coil.request.ImageRequest
import com.example.domain.model.ProductVisualKind
import com.example.ui.theme.BarlowCondensedFamily
import com.example.ui.theme.BfcGold
import com.example.ui.theme.BfcRed
import com.example.ui.theme.BfcSurfaceVariant
import com.example.ui.theme.BfcWhite

@Composable
fun BfcClocheIcon(
  modifier: Modifier = Modifier,
  color: Color = BfcWhite,
  accentColor: Color = BfcGold,
) {
  Canvas(modifier = modifier) {
    val w = size.width
    val h = size.height
    val cx = w / 2f
    drawCircle(color = color, radius = w * 0.08f, center = Offset(cx, h * 0.18f))
    val domePath = Path().apply {
      moveTo(w * 0.12f, h * 0.65f)
      cubicTo(
        w * 0.12f, h * 0.25f,
        w * 0.88f, h * 0.25f,
        w * 0.88f, h * 0.65f,
      )
      close()
    }
    drawPath(domePath, color = color)
    val shinePath = Path().apply {
      moveTo(w * 0.28f, h * 0.56f)
      quadraticTo(w * 0.34f, h * 0.38f, w * 0.48f, h * 0.35f)
    }
    drawPath(
      shinePath,
      color = color.copy(alpha = 0.22f),
      style = Stroke(width = w * 0.045f, cap = StrokeCap.Round),
    )
    drawRoundRect(
      color = color,
      topLeft = Offset(w * 0.06f, h * 0.71f),
      size = Size(w * 0.88f, h * 0.10f),
      cornerRadius = CornerRadius(h * 0.05f, h * 0.05f),
    )
    drawRoundRect(
      color = accentColor,
      topLeft = Offset(w * 0.22f, h * 0.86f),
      size = Size(w * 0.56f, h * 0.07f),
      cornerRadius = CornerRadius(h * 0.035f, h * 0.035f),
    )
  }
}

@Composable
fun BfcBrandMark(
  modifier: Modifier = Modifier,
  iconSize: Dp = 62.dp,
  wordmarkSize: TextUnit = 54.sp,
  taglineVisible: Boolean = true,
  tint: Color = BfcWhite,
) {
  Column(
    modifier = modifier,
    horizontalAlignment = Alignment.CenterHorizontally,
    verticalArrangement = Arrangement.spacedBy(2.dp),
  ) {
    BfcClocheIcon(
      modifier = Modifier.size(iconSize),
      color = tint,
      accentColor = if (tint == BfcWhite) BfcGold else BfcRed,
    )
    Text(
      text = "BFC",
      fontFamily = BarlowCondensedFamily,
      fontWeight = FontWeight.Bold,
      fontStyle = FontStyle.Italic,
      fontSize = wordmarkSize,
      lineHeight = wordmarkSize,
      letterSpacing = 2.sp,
      color = tint,
    )
    if (taglineVisible) {
      Text(
        text = "Food Delivered. Smarter.",
        fontSize = 13.sp,
        fontWeight = FontWeight.SemiBold,
        fontStyle = FontStyle.Italic,
        color = tint.copy(alpha = 0.92f),
      )
    }
  }
}

@Composable
fun BfcDoodleOverlay(modifier: Modifier = Modifier) {
  Canvas(modifier = modifier.fillMaxSize()) {
    val line = Color.White.copy(alpha = 0.07f)
    val stroke = Stroke(width = 2.2f, cap = StrokeCap.Round)
    val cols = 4
    val rows = 6
    val stepX = size.width / cols
    val stepY = size.height / rows
    for (r in 0..rows) {
      for (c in 0..cols) {
        val x = c * stepX + (if (r % 2 == 0) 20f else -10f)
        val y = r * stepY + 28f
        when ((r + c) % 4) {
          0 -> {
            val p = Path().apply {
              moveTo(x, y - 16f)
              lineTo(x + 22f, y + 20f)
              lineTo(x - 16f, y + 18f)
              close()
            }
            drawPath(p, color = line, style = stroke)
          }
          1 -> {
            drawRoundRect(line, Offset(x - 18f, y - 8f), Size(36f, 10f), CornerRadius(6f, 6f), stroke)
            drawRoundRect(line, Offset(x - 18f, y + 6f), Size(36f, 8f), CornerRadius(4f, 4f), stroke)
          }
          2 -> {
            drawCircle(line, radius = 16f, center = Offset(x, y), style = stroke)
            drawCircle(line, radius = 8f, center = Offset(x, y), style = stroke)
          }
          else -> {
            drawCircle(line, radius = 4f, center = Offset(x, y))
            drawCircle(line, radius = 12f, center = Offset(x + 12f, y - 10f), style = stroke)
          }
        }
      }
    }
  }
}

@Composable
fun BfcFoodPhoto(
  @DrawableRes resId: Int,
  contentDescription: String?,
  modifier: Modifier = Modifier,
  contentScale: ContentScale = ContentScale.Crop,
) {
  BfcFoodPhoto(
    imageUrl = null,
    fallbackResId = resId,
    contentDescription = contentDescription,
    modifier = modifier,
    contentScale = contentScale,
    targetSizePx = null,
  )
}

/**
 * Loads remote product photography or bundled studio food photography via Coil 2
 * with memory/disk caching, optional thumbnail downsampling, loading shimmer tint,
 * and automatic drawable fallback so broken or empty images never appear.
 */
@Composable
fun BfcFoodPhoto(
  imageUrl: String?,
  @DrawableRes fallbackResId: Int,
  contentDescription: String?,
  modifier: Modifier = Modifier,
  contentScale: ContentScale = ContentScale.Crop,
  targetSizePx: Int? = null,
) {
  val context = LocalContext.current
  val trimmedUrl = imageUrl?.trim()?.takeIf { it.isNotBlank() }
  val previewPainter = if (LocalInspectionMode.current) painterResource(fallbackResId) else null
  val fallbackPainter = painterResource(fallbackResId)
  var isLoading by remember(trimmedUrl, fallbackResId) { mutableStateOf(trimmedUrl != null) }

  val model = remember(trimmedUrl, fallbackResId, targetSizePx, context) {
    ImageRequest.Builder(context)
      .data(trimmedUrl ?: fallbackResId)
      .crossfade(220)
      .memoryCachePolicy(CachePolicy.ENABLED)
      .diskCachePolicy(CachePolicy.ENABLED)
      .apply {
        if (targetSizePx != null && targetSizePx > 0) {
          size(targetSizePx)
        }
      }
      .build()
  }

  Box(modifier = modifier.background(BfcSurfaceVariant)) {
    AsyncImage(
      model = model,
      contentDescription = contentDescription,
      placeholder = previewPainter ?: fallbackPainter,
      error = fallbackPainter,
      fallback = fallbackPainter,
      contentScale = contentScale,
      onLoading = { isLoading = true },
      onSuccess = { isLoading = false },
      onError = { isLoading = false },
      modifier = Modifier
        .fillMaxSize()
        .alpha(if (isLoading && trimmedUrl != null) 0.72f else 1f),
    )
  }
}

/**
 * Backward-compatible wrapper preserving existing call sites across all 13 screens.
 */
@Composable
fun BfcFoodArtwork(
  kind: ProductVisualKind,
  modifier: Modifier = Modifier,
  showBackdrop: Boolean = true,
  contentDescription: String? = null,
) {
  BfcFoodPhoto(
    resId = kind.drawableRes,
    contentDescription = contentDescription,
    modifier = modifier,
    contentScale = ContentScale.Crop,
  )
}
