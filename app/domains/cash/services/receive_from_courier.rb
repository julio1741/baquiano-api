module Cash
  # An operator counted the cash the courier brought and records it: the
  # handover is created already confirmed, since the person receiving it is
  # the one confirming it.
  class ReceiveFromCourier
    def self.call(courier:, received_by:, amount:, idempotency_key:)
      ActiveRecord::Base.transaction do
        courier.lock! # so two clicks with the same key can't both create one
        handover = Cash::InitiateHandover.call(
          courier: courier, received_by: received_by, amount: amount, idempotency_key: idempotency_key
        )
        handover.pending? ? Cash::ConfirmHandover.call(handover: handover) : handover
      end
    end
  end
end
