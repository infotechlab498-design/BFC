package com.example.presentation.screens

import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.FastOutSlowInEasing
import androidx.compose.animation.core.Spring
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBars
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBars
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.scale
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.unit.dp
import com.example.R
import com.example.presentation.components.BfcBrandMark
import com.example.presentation.components.BfcDoodleOverlay
import com.example.presentation.components.BfcFoodPhoto
import com.example.ui.theme.BfcRed
import com.example.ui.theme.BfcRedBright
import com.example.ui.theme.BfcRedDark
import com.example.ui.theme.BfcWhite
import kotlinx.coroutines.delay

@Composable
fun SplashScreen(
  onFinished: () -> Unit,
  modifier: Modifier = Modifier,
) {
  val logoScale = remember { Animatable(0.82f) }
  val logoAlpha = remember { Animatable(0f) }
  val plateScale = remember { Animatable(0.90f) }

  LaunchedEffect(Unit) {
    logoAlpha.animateTo(1f, tween(420, easing = FastOutSlowInEasing))
    logoScale.animateTo(1f, spring(dampingRatio = 0.65f, stiffness = Spring.StiffnessLow))
    plateScale.animateTo(1f, tween(420, easing = FastOutSlowInEasing))
    delay(1100)
    onFinished()
  }

  Box(
    modifier = modifier
      .fillMaxSize()
      .background(
        Brush.verticalGradient(
          colors = listOf(BfcRedBright, BfcRed, BfcRedDark),
        )
      )
      .clickable(onClick = onFinished),
  ) {
    BfcDoodleOverlay()

    Column(
      modifier = Modifier
        .fillMaxSize()
        .windowInsetsPadding(WindowInsets.statusBars)
        .windowInsetsPadding(WindowInsets.navigationBars)
        .padding(horizontal = 20.dp, vertical = 20.dp),
      horizontalAlignment = Alignment.CenterHorizontally,
      verticalArrangement = Arrangement.SpaceBetween,
    ) {
      Spacer(Modifier.height(10.dp))

      Column(
        horizontalAlignment = Alignment.CenterHorizontally,
        modifier = Modifier
          .scale(logoScale.value)
          .alpha(logoAlpha.value),
      ) {
        BfcBrandMark(
          iconSize = 78.dp,
          tint = BfcWhite,
        )
        Spacer(Modifier.height(6.dp))
        Text(
          text = "BFCpak.com • Pakistan",
          style = MaterialTheme.typography.labelMedium,
          color = Color.White.copy(alpha = 0.85f),
        )
      }

      Column(
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(14.dp),
      ) {
        Surface(
          shape = CircleShape,
          color = BfcWhite,
          shadowElevation = 12.dp,
          border = BorderStroke(4.dp, BfcWhite.copy(alpha = 0.35f)),
          modifier = Modifier
            .size(184.dp)
            .scale(plateScale.value)
            .alpha(logoAlpha.value),
        ) {
          BfcFoodPhoto(
            resId = R.drawable.img_pizza_tikka,
            contentDescription = "BFC Fresh Chicken Tikka Pizza",
            modifier = Modifier
              .fillMaxSize()
              .clip(CircleShape),
          )
        }
        CircularProgressIndicator(
          color = BfcWhite,
          strokeWidth = 2.6.dp,
          modifier = Modifier.size(26.dp),
        )
        Text(
          text = "Tap to continue",
          style = MaterialTheme.typography.bodySmall,
          color = BfcWhite.copy(alpha = 0.72f),
        )
      }
    }
  }
}
