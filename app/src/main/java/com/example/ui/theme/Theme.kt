package com.example.ui.theme

import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Shapes
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.ui.unit.dp

private val BfcLightColorScheme = lightColorScheme(
  primary = BfcRed,
  onPrimary = BfcWhite,
  primaryContainer = BfcRedSoft,
  onPrimaryContainer = BfcRedDark,
  secondary = BfcCharcoal,
  onSecondary = BfcWhite,
  secondaryContainer = BfcSurfaceVariant,
  onSecondaryContainer = BfcCharcoal,
  tertiary = BfcOrange,
  onTertiary = BfcWhite,
  tertiaryContainer = BfcOrangeSoft,
  onTertiaryContainer = BfcOrange,
  background = BfcBackground,
  onBackground = BfcCharcoal,
  surface = BfcWhite,
  onSurface = BfcCharcoal,
  surfaceVariant = BfcSurfaceVariant,
  onSurfaceVariant = BfcMutedText,
  outline = BfcBorder,
  outlineVariant = BfcBorder,
  error = BfcRedDark,
  onError = BfcWhite,
)

val BfcShapes = Shapes(
  small = RoundedCornerShape(10.dp),
  medium = RoundedCornerShape(16.dp),
  large = RoundedCornerShape(22.dp),
  extraLarge = RoundedCornerShape(28.dp),
)

@Composable
fun BfcTheme(content: @Composable () -> Unit) {
  MaterialTheme(
    colorScheme = BfcLightColorScheme,
    typography = BfcTypography,
    shapes = BfcShapes,
    content = content,
  )
}
