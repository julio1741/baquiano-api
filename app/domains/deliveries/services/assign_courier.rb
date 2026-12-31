module Deliveries
  # Manual dispatch. Until the assigned courier accepts, an operator can hand
  # the delivery to someone else (they didn't answer, they can't go).
  class AssignCourier
    def self.call(delivery:, courier:)
      unless courier.active? && courier.approval_status_approved?
        raise ConflictError.new("this courier cannot take deliveries", code: "courier_unavailable")
      end
      # Otherwise it only surfaces at the customer's door, when collecting fails.
      if delivery.order.payment_method == "cash" && !courier.cash_enabled
        raise ConflictError.new("this courier is not enabled to collect cash", code: "cash_not_enabled")
      end

      delivery.with_lock do
        if delivery.status_assigned?
          delivery.update!(courier: courier, assigned_at: Time.current)
        else
          Deliveries::TransitionDelivery.call(
            delivery: delivery, to_status: "assigned", actor_type: "system", extra_attrs: { courier_id: courier.id }
          )
        end
      end
      delivery
    end
  end
end
