module Api
  module V1
    module Admin
      # What an operator needs to act on a payment, delivery or refund without
      # looking anything up: which order, whose it is, and how to reach them.
      # Includes the customer's phone, so only for platform-level endpoints.
      module OrderContext
        ORDER_CONTEXT_INCLUDES = [ { customer: :user }, { delivery: { courier: :user } } ].freeze

        private

        def order_context(order)
          customer = order.customer.user
          {
            id: order.id,
            public_number: order.public_number,
            current_status: order.current_status,
            payment_method: order.payment_method,
            total_amount: order.total_amount,
            currency: order.currency,
            branch_name: order.merchant_snapshot["branch_name"],
            customer_name: "#{customer.first_name} #{customer.last_name}",
            customer_phone: Phone.e164(customer.phone_country_code, customer.phone_number),
            delivery_address: order.address_snapshot["original_text"],
            courier_name: order.delivery&.courier&.user&.first_name
          }
        end
      end
    end
  end
end
