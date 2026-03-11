# frozen_string_literal: true

module PlutusTally
  # Extends Plutus::Entry with:
  #   - voucher_type (Sales, Purchase, Receipt, Payment, Journal, Contra, Debit Note, Credit Note)
  #   - narration (Tally's free-text description field)
  #   - cost_centre
  #   - reference_number (invoice/voucher number)
  #   - party (polymorphic)
  #   - GST summary
  #   - bank reconciliation flag
  #
  module EntryExtensions
    extend ActiveSupport::Concern

    VOUCHER_TYPES = %w[
      Sales
      Purchase
      Receipt
      Payment
      Journal
      Contra
      DebitNote
      CreditNote
    ].freeze

    included do
      # ── Voucher type ──────────────────────────────────────────────────
      validates :voucher_type, inclusion: { in: VOUCHER_TYPES }, allow_blank: true

      # ── Party ─────────────────────────────────────────────────────────
      belongs_to :party, polymorphic: true, optional: true

      # ── Cost Centre ───────────────────────────────────────────────────
      belongs_to :cost_centre,
                 class_name:  "PlutusTally::CostCentre",
                 optional:    true,
                 foreign_key: :plutus_tally_cost_centre_id

      # ── Bank reconciliation ───────────────────────────────────────────
      scope :unreconciled, -> { where(reconciled: false).or(where(reconciled: nil)) }
      scope :reconciled,   -> { where(reconciled: true) }
      scope :by_voucher,   ->(type) { where(voucher_type: type) }
      scope :by_party,     ->(party) { where(party: party) }
      scope :in_period,    ->(from, to) { where(date: from..to) }
    end

    # Build a Sales voucher entry with optional GST
    # ──────────────────────────────────────────────
    # Example:
    #   Plutus::Entry.build_sales(
    #     description:     "Lot #42 - Dabbi 50 qtl",
    #     party:           buyer,
    #     sales_account:   "Chilli Sales",
    #     debtor_account:  "Sundar Traders",   # Sundry Debtor
    #     amount:          1_20_000,
    #     gst_rate:        5.0,
    #     interstate:      false,
    #     hsn_code:        "0904",
    #     cost_centre:     cost_centre,
    #     date:            Date.today
    #   )
    def self.build_sales(description:, party: nil, sales_account:, debtor_account:,
                         amount:, gst_rate: 0, interstate: false, hsn_code: nil,
                         cost_centre: nil, date: Date.today, reference_number: nil)

      gst = Gst::Calculator.new(amount: amount, rate: gst_rate,
                                transaction_type: :sales, interstate: interstate,
                                hsn_code: hsn_code)

      debits  = [{ account_name: debtor_account, amount: gst.total_with_tax }]
      credits = [{ account_name: sales_account,  amount: amount }]
      credits += gst.tax_entry_lines[:credits] unless gst.exempt?

      build_entry(description: description, voucher_type: "Sales", party: party,
                  debits: debits, credits: credits, cost_centre: cost_centre,
                  date: date, reference_number: reference_number)
    end

    # Build a Purchase voucher entry with optional GST / ITC
    def self.build_purchase(description:, party: nil, purchase_account:, creditor_account:,
                            amount:, gst_rate: 0, interstate: false, hsn_code: nil,
                            cost_centre: nil, date: Date.today, reference_number: nil)

      gst = Gst::Calculator.new(amount: amount, rate: gst_rate,
                                transaction_type: :purchase, interstate: interstate,
                                hsn_code: hsn_code)

      debits  = [{ account_name: purchase_account, amount: amount }]
      debits  += gst.tax_entry_lines[:debits] unless gst.exempt?
      credits = [{ account_name: creditor_account, amount: gst.total_with_tax }]

      build_entry(description: description, voucher_type: "Purchase", party: party,
                  debits: debits, credits: credits, cost_centre: cost_centre,
                  date: date, reference_number: reference_number)
    end

    # Build a Receipt voucher (cash/cheque received from debtor)
    def self.build_receipt(description:, party: nil, bank_or_cash_account:,
                           debtor_account:, amount:, date: Date.today,
                           reference_number: nil, reconciled: false)

      build_entry(description: description, voucher_type: "Receipt", party: party,
                  debits:  [{ account_name: bank_or_cash_account, amount: amount }],
                  credits: [{ account_name: debtor_account,       amount: amount }],
                  date: date, reference_number: reference_number, reconciled: reconciled)
    end

    # Build a Payment voucher (cash/cheque paid to creditor)
    def self.build_payment(description:, party: nil, bank_or_cash_account:,
                           creditor_account:, amount:, tds_section: nil,
                           date: Date.today, reference_number: nil, reconciled: false)

      credits = [{ account_name: bank_or_cash_account, amount: amount }]
      debits  = []

      if tds_section
        tds = Tds::Calculator.new(party_name: party.try(:name) || creditor_account,
                                  amount: amount, section: tds_section)
        debits  << { account_name: creditor_account, amount: tds.net_payable }
        credits += tds.entry_lines[:credits]
      else
        debits << { account_name: creditor_account, amount: amount }
      end

      build_entry(description: description, voucher_type: "Payment", party: party,
                  debits: debits, credits: credits,
                  date: date, reference_number: reference_number, reconciled: reconciled)
    end

    # Build a Journal voucher (adjustments, provisions, depreciation)
    def self.build_journal(description:, debits:, credits:, party: nil,
                           cost_centre: nil, date: Date.today, reference_number: nil)
      build_entry(description: description, voucher_type: "Journal", party: party,
                  debits: debits, credits: credits, cost_centre: cost_centre,
                  date: date, reference_number: reference_number)
    end

    # Build a Contra voucher (Cash <-> Bank transfers)
    def self.build_contra(description:, from_account:, to_account:, amount:,
                          date: Date.today, reference_number: nil)
      build_entry(description: description, voucher_type: "Contra", party: nil,
                  debits:  [{ account_name: to_account,   amount: amount }],
                  credits: [{ account_name: from_account, amount: amount }],
                  date: date, reference_number: reference_number)
    end

    # Reconcile this entry against bank statement
    def reconcile!(bank_date: Date.today, bank_reference: nil)
      update!(reconciled: true, bank_date: bank_date, bank_reference: bank_reference)
    end

    private_class_method def self.build_entry(description:, voucher_type:, debits:, credits:,
                                              party: nil, cost_centre: nil, date: Date.today,
                                              reference_number: nil, reconciled: false)
      entry = Plutus::Entry.build(
        description:      description,
        date:             date,
        debits:           debits,
        credits:          credits
      )
      entry.voucher_type      = voucher_type
      entry.party             = party             if party
      entry.cost_centre       = cost_centre       if cost_centre
      entry.reference_number  = reference_number  if reference_number
      entry.reconciled        = reconciled
      entry
    end
  end
end
