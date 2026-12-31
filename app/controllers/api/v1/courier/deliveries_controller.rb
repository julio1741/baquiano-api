module Api
  module V1
    module Courier
      class DeliveriesController < Api::V1::BaseController
        include Authenticatable
        include Api::V1::Courier::CourierScoped

        # The customer's contact details are only the courier's business while
        # they're carrying the order: not before accepting, nor in the history.
        CONTACT_STATUSES = %w[accepted at_merchant picked_up en_route at_customer].freeze
        LIST_LIMIT = 50

        def index
          deliveries = current_courier.deliveries.order(created_at: :desc).limit(LIST_LIMIT)
            .includes(:branch, order: [ :order_items, :payment_intent, { customer: :user } ])
          render json: deliveries.map { |delivery| delivery_body(delivery) }
        end

        def show
          delivery = current_courier.deliveries.find(params[:id])
          render json: delivery_body(delivery)
        end

        # Only for deliveries an admin assigned by hand; one won through a
        # dispatch offer is already accepted (Dispatch::RespondToOffer).
        def accept
          render json: delivery_body(transition(to_status: "accepted"))
        end

        def arrive_at_merchant
          render json: delivery_body(transition(to_status: "at_merchant"))
        end

        def confirm_pickup
          delivery = current_courier.deliveries.find(params[:id])
          authorize delivery, :update_status?
          Deliveries::ConfirmPickup.call(delivery: delivery, courier: current_courier)
          render json: delivery_body(delivery.reload)
        end

        def arrive_at_customer
          render json: delivery_body(transition(to_status: "at_customer"))
        end

        def confirm_delivery
          render json: delivery_body(transition(to_status: "delivered", pin: params[:pin]))
        end

        def fail_delivery
          delivery = current_courier.deliveries.find(params[:id])
          authorize delivery, :update_status?
          Deliveries::FailByCourier.call(
            delivery: delivery, courier: current_courier, failure_reason: params[:failure_reason]
          )
          render json: delivery_body(delivery.reload)
        end

        def collect_cash_payment
          delivery = current_courier.deliveries.find(params[:id])
          unless delivery.status_at_customer?
            raise ConflictError.new("cash is collected at the customer's door", code: "not_at_customer")
          end

          payment_intent = delivery.order.payment_intent
          Cash::CollectCashPayment.call(payment_intent: payment_intent, courier: current_courier)
          render json: { payment_intent_status: payment_intent.reload.status }
        end

        def record_pos_payment
          delivery = current_courier.deliveries.find(params[:id])
          payment_intent = delivery.order.payment_intent
          Payments::RecordPosPayment.call(
            payment_intent: payment_intent, confirmed_by: current_user, terminal_owner: current_courier,
            receipt_reference: params[:receipt_reference]
          )
          render json: { payment_intent_status: payment_intent.reload.status }
        end

        private

        def transition(to_status:, pin: nil)
          delivery = current_courier.deliveries.find(params[:id])
          authorize delivery, :update_status?
          Deliveries::TransitionDelivery.call(
            delivery: delivery, to_status: to_status, actor_type: "courier", actor_courier: current_courier,
            pin: pin
          )
          delivery.reload
        end

        def delivery_body(delivery)
          {
            id: delivery.id, order_id: delivery.order_id, status: delivery.status,
            pickup_location: point_body(delivery.pickup_location),
            dropoff_location: (point_body(delivery.dropoff_location) if contact_visible?(delivery)),
            assigned_at: delivery.assigned_at, accepted_at: delivery.accepted_at,
            arrived_at_merchant_at: delivery.arrived_at_merchant_at, picked_up_at: delivery.picked_up_at,
            arrived_at_customer_at: delivery.arrived_at_customer_at, delivered_at: delivery.delivered_at,
            failed_at: delivery.failed_at, failure_reason: delivery.failure_reason,
            order: order_body(delivery.order), branch: branch_body(delivery.branch),
            customer: (customer_body(delivery.order) if contact_visible?(delivery))
          }
        end

        def contact_visible?(delivery) = CONTACT_STATUSES.include?(delivery.status)

        def order_body(order)
          {
            public_number: order.public_number, payment_method: order.payment_method,
            payment_captured: order.payment_intent&.status_captured? || false,
            total_amount: order.total_amount, currency: order.currency,
            items: order.order_items.map { |item| { name: item.name_snapshot, quantity: item.quantity } }
          }
        end

        def branch_body(branch)
          { name: branch.name, address_text: branch.address_text }
        end

        def customer_body(order)
          user = order.customer.user
          {
            name: order.address_snapshot["recipient_name"], address_text: order.address_snapshot["original_text"],
            phone: Phone.e164(user.phone_country_code, user.phone_number)
          }
        end

        def point_body(point)
          return nil unless point

          { latitude: point.y, longitude: point.x }
        end
      end
    end
  end
end
