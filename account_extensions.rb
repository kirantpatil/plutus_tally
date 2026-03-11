# frozen_string_literal: true

module PlutusTally
  # Extends Plutus::Account with:
  #   - account_group (parent-child Tally group hierarchy)
  #   - party association (Farmer / Buyer / Agent polymorphic)
  #   - gstin field
  #   - cost_centre tagging
  #   - balance_as_of (date-range helper)
  #
  module AccountExtensions
    extend ActiveSupport::Concern

    included do
      # ── Group hierarchy ─────────────────────────────────────────────────
      belongs_to :account_group,
                 class_name:  "PlutusTally::AccountGroup",
                 optional:    true,
                 foreign_key: :plutus_tally_account_group_id

      # ── Party (polymorphic: Farmer, Buyer, Agent) ────────────────────
      belongs_to :party, polymorphic: true, optional: true

      # ── Cost Centre ──────────────────────────────────────────────────
      belongs_to :cost_centre,
                 class_name:  "PlutusTally::CostCentre",
                 optional:    true,
                 foreign_key: :plutus_tally_cost_centre_id

      # ── Validations ──────────────────────────────────────────────────
      validates :gstin, format: { with: /\A\d{2}[A-Z]{5}\d{4}[A-Z]{1}[A-Z\d]{1}[Z]{1}[A-Z\d]{1}\z/,
                                  message: "must be a valid 15-character GSTIN" },
                        allow_blank: true

      # ── Scopes ───────────────────────────────────────────────────────
      scope :sundry_debtors,   -> { joins(:account_group).where(plutus_tally_account_groups: { name: "Sundry Debtors" }) }
      scope :sundry_creditors, -> { joins(:account_group).where(plutus_tally_account_groups: { name: "Sundry Creditors" }) }
      scope :bank_accounts,    -> { joins(:account_group).where(plutus_tally_account_groups: { name: "Bank Accounts" }) }
      scope :duties_and_taxes, -> { joins(:account_group).where(plutus_tally_account_groups: { name: "Duties & Taxes" }) }
      scope :by_group,         ->(group_name) { joins(:account_group).where(plutus_tally_account_groups: { name: group_name }) }
      scope :by_cost_centre,   ->(cc_name) { joins(:cost_centre).where(plutus_tally_cost_centres: { name: cc_name }) }
    end

    # Balance within a date range (wraps Plutus's existing balance method)
    def balance_between(from_date:, to_date: Date.today)
      balance(from_date: from_date.to_s, to_date: to_date.to_s)
    end

    # Outstanding (positive = amount owed to us; negative = we owe)
    def outstanding
      balance
    end

    # Ledger statement: sorted transactions for this account
    def ledger_statement(from_date: nil, to_date: nil)
      scope = amounts.includes(:entry)
      scope = scope.where("plutus_entries.date >= ?", from_date) if from_date
      scope = scope.where("plutus_entries.date <= ?", to_date)   if to_date
      scope.joins(:entry).order("plutus_entries.date ASC")
    end

    # Ageing analysis buckets (0-30, 31-60, 61-90, 90+ days)
    def ageing_analysis(as_of: Date.today)
      {
        "0-30 days"  => balance_between(from_date: as_of - 30,  to_date: as_of),
        "31-60 days" => balance_between(from_date: as_of - 60,  to_date: as_of - 31),
        "61-90 days" => balance_between(from_date: as_of - 90,  to_date: as_of - 61),
        "90+ days"   => balance_between(from_date: Date.new(2000, 1, 1), to_date: as_of - 91),
      }
    end
  end
end
