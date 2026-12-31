module Deliveries
  # An undelivered order that was already paid opens a refund request, so the
  # customer's money shows up in the admin's queue instead of being forgotten.
  class FailByCourier
    def self.call(delivery:, courier:, failure_reason:)
      order = delivery.order
      ActiveRecord::Base.transaction do
        delivery.lock!
        payment_intent = order.payment_intent
        paid = payment_intent&.status_captured?
        if paid && payment_intent.payment_method_cash?
          raise ConflictError.new("cash was already collected for this order", code: "cash_already_collected")
        end

        Deliveries::TransitionDelivery.call(
          delivery: delivery, to_status: "failed", actor_type: "courier", actor_courier: courier,
          failure_reason: failure_reason
        )
        if paid
          Payments::RequestRefund.call(
            order: order.reload, requested_by: courier.user, reason_code: "delivery_failed",
            reason_notes: failure_reason, amount: payment_intent.amount,
            idempotency_key: "delivery-failed-#{delivery.id}"
          )
        end
      end
      delivery
    end
  end
end
