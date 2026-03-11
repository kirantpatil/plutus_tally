# frozen_string_literal: true

module PlutusTally
  # InventoryItem
  # ─────────────
  # Links physical stock (chilli lots, arrivals) to the financial ledger.
  # Each movement posts a corresponding Plutus::Entry automatically.
  #
  # Stock Groups mirror Tally:
  #   stock_group  → e.g. "Byadgi Chilli"
  #   stock_item   → e.g. "Dabbi", "KDL", "Teja", "5531", "Rudra"
  #   godown       → e.g. "APMC Yard A", "Cold Storage B"
  #   unit         → "Quintal" (Q)
  #   batch        → Lot ID / Arrival batch
  #
  class InventoryItem < ApplicationRecord
    self.table_name = "plutus_tally_inventory_items"

    MOVEMENT_TYPES = %w[inward outward transfer adjustment].freeze
    VALUATION_METHODS = %w[fifo average].freeze

    # ── Associations ──────────────────────────────────────────────────────────
    belongs_to :party, polymorphic: true, optional: true  # farmer / buyer
    has_many   :stock_movements, class_name: "PlutusTally::StockMovement",
                                 dependent: :destroy

    # ── Validations ───────────────────────────────────────────────────────────
    validates :stock_item,  presence: true
    validates :stock_group, presence: true
    validates :unit,        presence: true
    validates :hsn_code,    presence: true

    # ── Scopes ────────────────────────────────────────────────────────────────
    scope :by_variety, ->(variety) { where(stock_item: variety) }
    scope :by_godown,  ->(godown)  { where(godown: godown) }
    scope :by_group,   ->(group)   { where(stock_group: group) }

    # ── Stock Movement (Inward / Outward) ─────────────────────────────────────
    # Records a stock movement AND creates the linked Plutus entry
    #
    # Example (chilli lot arrived from farmer):
    #   item.record_inward!(
    #     quantity:         50,          # quintals
    #     rate_per_unit:    4500,        # ₹ per quintal
    #     batch:            "LOT-2024-042",
    #     godown:           "APMC Yard A",
    #     party:            farmer,
    #     date:             Date.today,
    #     cost_centre:      cc_dabbi
    #   )
    def record_inward!(quantity:, rate_per_unit:, batch: nil, godown: nil,
                       party: nil, date: Date.today, cost_centre: nil,
                       purchase_account: "Purchases", creditor_account: nil)
      amount = (quantity.to_d * rate_per_unit.to_d).round(2)
      creditor_account ||= party.try(:name) || "Sundry Creditors"

      movement = stock_movements.create!(
        movement_type: "inward",
        quantity:      quantity,
        rate:          rate_per_unit,
        amount:        amount,
        batch:         batch,
        godown:        godown,
        date:          date
      )

      # Post to Plutus: Debit Purchases, Credit Creditor
      entry = Plutus::Entry.build_purchase(
        description:      "Inward: #{quantity} #{unit} #{stock_item} — Batch #{batch}",
        party:            party,
        purchase_account: purchase_account,
        creditor_account: creditor_account,
        amount:           amount,
        gst_rate:         0,   # agricultural produce — GST exempt at farm gate
        hsn_code:         hsn_code,
        cost_centre:      cost_centre,
        date:             date
      )
      entry.save!
      movement.update!(plutus_entry_id: entry.id)
      movement
    end

    # Records outward movement (sale from stock) + Plutus Sales entry
    def record_outward!(quantity:, rate_per_unit:, batch: nil, godown: nil,
                        party: nil, date: Date.today, cost_centre: nil,
                        sales_account: "Chilli Sales", debtor_account: nil,
                        gst_rate: 0, interstate: false)
      amount = (quantity.to_d * rate_per_unit.to_d).round(2)
      debtor_account ||= party.try(:name) || "Sundry Debtors"

      movement = stock_movements.create!(
        movement_type: "outward",
        quantity:      -quantity.to_d,
        rate:          rate_per_unit,
        amount:        amount,
        batch:         batch,
        godown:        godown,
        date:          date
      )

      entry = Plutus::Entry.build_sales(
        description:    "Outward: #{quantity} #{unit} #{stock_item} — Batch #{batch}",
        party:          party,
        sales_account:  sales_account,
        debtor_account: debtor_account,
        amount:         amount,
        gst_rate:       gst_rate,
        interstate:     interstate,
        hsn_code:       hsn_code,
        cost_centre:    cost_centre,
        date:           date
      )
      entry.save!
      movement.update!(plutus_entry_id: entry.id)
      movement
    end

    # Current stock on hand (quantity)
    def quantity_on_hand(godown: nil)
      scope = stock_movements
      scope = scope.where(godown: godown) if godown
      scope.sum(:quantity)
    end

    # Value of stock on hand at average cost
    def value_on_hand
      movements = stock_movements.inward.order(:date)
      return 0 if movements.empty?
      total_qty   = movements.sum(:quantity)
      total_value = movements.sum(:amount)
      return 0 if total_qty.zero?
      avg_rate = total_value / total_qty
      avg_rate * quantity_on_hand
    end

    # Stock summary
    def stock_summary
      {
        stock_item:       stock_item,
        stock_group:      stock_group,
        unit:             unit,
        hsn_code:         hsn_code,
        quantity_on_hand: quantity_on_hand,
        value_on_hand:    value_on_hand,
        godown_wise:      godown_stock_summary,
      }
    end

    private

    def godown_stock_summary
      stock_movements.group(:godown).sum(:quantity)
    end
  end
end
