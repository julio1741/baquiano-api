module Orders
  # A mobile_payment order is already paid by the time the merchant sees it,
  # so rejecting it must open the refund too — otherwise the customer's money
  # is kept with nothing in the admin's queue to say so.
  class RejectByMerchant
    def self.call(order:, staff_user:, reason_code:, notes: nil, idempotency_key: nil)
      ActiveRecord::Base.transaction do
        Orders::TransitionOrder.call(
          order: order, to_status: "merchant_rejected", actor_type: "merchant_staff", actor_user: staff_user,
          reason_code: reason_code, notes: notes, idempotency_key: idempotency_key
        )

        payment_intent = order.payment_intent
        if payment_intent&.status_captured?
          Payments::RequestRefund.call(
            order: order, requested_by: staff_user, reason_code: "merchant_rejected", amount: payment_intent.amount,
            idempotency_key: "merchant-rejected-#{order.id}"
          )
        end
      end
      order
    end
  end
end
