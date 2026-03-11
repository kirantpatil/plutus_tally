# frozen_string_literal: true

module PlutusTally
  # TDS Engine
  # ──────────
  # Handles Tax Deducted at Source (TDS) for commission agents and contractors.
  # Relevant for Byadgi APMC: commission agents (Section 194H) above ₹15,000/year.
  #
  # Usage:
  #   tds = PlutusTally::Tds::Calculator.new(
  #     party_name: "SVK Commission",
  #     amount:      25_000,
  #     section:    :sec_194h   # commission agent
  #   )
  #   tds.applicable?         # => true
  #   tds.tds_amount          # => 2_500
  #   tds.net_payable         # => 22_500
  #   tds.entry_lines         # => { debits: [...], credits: [...] }
  #
  module Tds
    # TDS Sections relevant to agricultural trading / commission business
    SECTIONS = {
      sec_194h: {
        description:      "Commission or Brokerage",
        rate:             10.0,
        threshold:        15_000,   # annual threshold in INR
        account_name:     "TDS Payable - 194H",
        applicable_to:    "Commission agents, brokers"
      },
      sec_194c: {
        description:      "Contractor / Sub-contractor",
        rate:             1.0,      # 1% for individuals, 2% for companies
        threshold:        30_000,   # per transaction; 1,00,000 annual
        account_name:     "TDS Payable - 194C",
        applicable_to:    "Transport contractors, labour contractors"
      },
      sec_194i: {
        description:      "Rent",
        rate:             10.0,
        threshold:        240_000,  # annual
        account_name:     "TDS Payable - 194I",
        applicable_to:    "Godown / warehouse rent"
      },
      sec_194j: {
        description:      "Professional / Technical Services",
        rate:             10.0,
        threshold:        30_000,
        account_name:     "TDS Payable - 194J",
        applicable_to:    "Accountants, consultants, IT services"
      }
    }.freeze

    class Calculator
      attr_reader :party_name, :amount, :section_key

      def initialize(party_name:, amount:, section: :sec_194h)
        @party_name  = party_name
        @amount      = amount.to_d
        @section_key = section.to_sym
      end

      def section
        SECTIONS.fetch(section_key) { raise ArgumentError, "Unknown TDS section: #{section_key}" }
      end

      def applicable?
        amount >= section[:threshold]
      end

      def tds_amount
        return 0 unless applicable?
        (amount * section[:rate] / 100).round(2)
      end

      def net_payable
        amount - tds_amount
      end

      # Returns line items to add into a Plutus::Entry for the commission payment
      # Debit: Commission Expense (already in main entry)
      # Credit: TDS Payable (new liability)
      # Credit: Party ledger (net payable)
      def entry_lines
        return { debits: [], credits: [] } unless applicable?

        {
          debits:  [],
          credits: [
            { account_name: section[:account_name], amount: tds_amount }
          ]
        }
      end

      def summary
        {
          party:       party_name,
          section:     section_key,
          description: section[:description],
          gross:       amount,
          tds_rate:    section[:rate],
          tds_amount:  tds_amount,
          net_payable: net_payable,
          applicable:  applicable?
        }
      end
    end

    def self.seed_tds_accounts!
      SECTIONS.each do |_key, attrs|
        Plutus::Liability.find_or_create_by!(name: attrs[:account_name])
      end
      Rails.logger.info "[PlutusTally::Tds] Seeded #{SECTIONS.size} TDS liability accounts."
    end
  end
end
