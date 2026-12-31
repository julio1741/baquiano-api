module Payments
  # The order won't reach the customer. If it was already paid, queue the
  # refund — otherwise the money is kept with nothing in the admin's queue to
  # say so. Call it in the same transaction that ends the order.
  class RefundUnfulfilledOrder
    def self.call(order:, requested_by:, reason_code:, reason_notes: nil)
      payment_intent = order.payment_intent&.reload
      return unless payment_intent&.status_captured?

      Payments::RequestRefund.call(
        order: order, requested_by: requested_by, reason_code: reason_code, reason_notes: reason_notes,
        amount: payment_intent.amount, idempotency_key: "unfulfilled-#{order.id}"
      )
    end
  end
end
