package com.example.presentation.state

import com.example.domain.model.CategoryId

enum class BottomNavTab(val label: String) {
  HOME("Home"),
  CATEGORIES("Categories"),
  OFFERS("Offers"),
  ORDERS("Orders"),
  PROFILE("Profile"),
}

sealed interface BfcRoute {
  data object Splash : BfcRoute
  data object Home : BfcRoute
  data object Categories : BfcRoute
  data class ProductListing(val categoryId: CategoryId? = null, val initialQuery: String = "") : BfcRoute
  data class ProductDetail(val productId: String) : BfcRoute
  data object SpecialOffers : BfcRoute
  data class OfferDetail(val offerId: String) : BfcRoute
  data class DealDetail(val dealId: String) : BfcRoute
  data object Cart : BfcRoute
  data object Login : BfcRoute
  data object Signup : BfcRoute
  data object Checkout : BfcRoute
  data class OrderConfirmation(val orderId: String) : BfcRoute
  data object Orders : BfcRoute
  data class OrderTracking(val orderId: String) : BfcRoute
  data object Profile : BfcRoute
  data object CustomerReviews : BfcRoute
}

fun BfcRoute.toBottomTab(): BottomNavTab? = when (this) {
  BfcRoute.Home -> BottomNavTab.HOME
  BfcRoute.Categories, is BfcRoute.ProductListing -> BottomNavTab.CATEGORIES
  BfcRoute.SpecialOffers, is BfcRoute.OfferDetail, is BfcRoute.DealDetail -> BottomNavTab.OFFERS
  BfcRoute.Orders, is BfcRoute.OrderTracking -> BottomNavTab.ORDERS
  BfcRoute.Profile, BfcRoute.CustomerReviews -> BottomNavTab.PROFILE
  else -> null
}
