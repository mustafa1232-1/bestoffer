// Temporary UI estimate only. Backend preview remains the source of truth
// before order confirmation and final reporting.
const int estimatedServiceFeeIqd = 500;
const int deliveryFeeIqd = 500;
const int maximumGroupedDeliveryFeeIqd = 1000;

double calcGroupedDeliveryFee(Iterable<double> storeDeliveryFees) {
  var total = 0.0;
  for (final (index, fee) in storeDeliveryFees.take(3).indexed) {
    if (fee > 0) {
      total += index == 0 ? deliveryFeeIqd : deliveryFeeIqd / 2;
    }
  }
  return total;
}

double calcEstimatedServiceFee(double subtotal) {
  if (subtotal <= 0) return 0;
  return estimatedServiceFeeIqd.toDouble();
}

double calcOrderTotal(double subtotal) {
  return subtotal + calcEstimatedServiceFee(subtotal) + deliveryFeeIqd;
}
