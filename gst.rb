# frozen_string_literal: true

module PlutusTally
  # GST Engine
  # ──────────
  # Handles automatic CGST/SGST (intra-state) and IGST (inter-state) split
  # for sales, purchase, and commission entries.
  #
  # Usage:
  #   gst = PlutusTally::Gst.new(
  #     amount:           10_000,
  #     rate:             5.0,           # percent e.g. 5 for 5% GST
  #     transaction_type: :sales,        # :sales | :purchase | :commission
  #     interstate:       false,         # true = IGST, false = CGST+SGST
  #     hsn_code:         "0904"         # spices HSN
  #   )
  #   gst.tax_entries  # => array of {account_name:, amount:} hashes for Plutus
  #
  module Gst
    # Standard GST rates for agricultural commodities relevant to Byadgi chilli
    COMMODITY_RATES = {
      "0904" => { description: "Pepper & Chilli (dried/crushed/powdered)", rate: 5.0 },
      "0906" => { description: "Cinnamon & Spices",                        rate: 5.0 },
      "2103" => { description: "Sauces, mixed condiments",                  rate: 12.0 },
      "commission" => { description: "Commission Agent Services",           rate: 18.0 },
      "transport"  => { description: "GTA Transport Services",              rate: 5.0 },
    }.freeze

    # Accounts that must exist (created by seed) for GST to function
    TAX_ACCOUNTS = {
      output_cgst:  { name: "Output CGST",  group: "Duties & Taxes", type: "Plutus::Liability" },
      output_sgst:  { name: "Output SGST",  group: "Duties & Taxes", type: "Plutus::Liability" },
      output_igst:  { name: "Output IGST",  group: "Duties & Taxes", type: "Plutus::Liability" },
      input_cgst:   { name: "Input CGST",   group: "Duties & Taxes", type: "Plutus::Asset" },
      input_sgst:   { name: "Input SGST",   group: "Duties & Taxes", type: "Plutus::Asset" },
      input_igst:   { name: "Input IGST",   group: "Duties & Taxes", type: "Plutus::Asset" },
      tds_payable:  { name: "TDS Payable",  group: "Duties & Taxes", type: "Plutus::Liability" },
    }.freeze

    class Calculator
      attr_reader :amount, :rate, :transaction_type, :interstate, :hsn_code

      def initialize(amount:, rate:, transaction_type: :sales, interstate: false, hsn_code: nil)
        @amount           = amount.to_d
        @rate             = rate.to_d
        @transaction_type = transaction_type.to_sym
        @interstate       = interstate
        @hsn_code         = hsn_code
      end

      def tax_amount
        (amount * rate / 100).round(2)
      end

      def cgst_amount
        interstate ? 0 : (tax_amount / 2).round(2)
      end

      def sgst_amount
        interstate ? 0 : (tax_amount - cgst_amount)
      end

      def igst_amount
        interstate ? tax_amount : 0
      end

      def total_with_tax
        amount + tax_amount
      end

      # Returns debit/credit line items to merge into a Plutus::Entry
      # For SALES: tax is a credit (output tax = liability)
      # For PURCHASE: tax is a debit (input tax = asset / ITC)
      def tax_entry_lines
        lines = { debits: [], credits: [] }

        if sales?
          if interstate
            lines[:credits] << { account_name: "Output IGST", amount: igst_amount }
          else
            lines[:credits] << { account_name: "Output CGST", amount: cgst_amount }
            lines[:credits] << { account_name: "Output SGST", amount: sgst_amount }
          end
        elsif purchase?
          if interstate
            lines[:debits] << { account_name: "Input IGST", amount: igst_amount }
          else
            lines[:debits] << { account_name: "Input CGST", amount: cgst_amount }
            lines[:debits] << { account_name: "Input SGST", amount: sgst_amount }
          end
        end

        lines
      end

      def exempt?
        rate.zero?
      end

      def summary
        {
          hsn_code:       hsn_code,
          taxable_amount: amount,
          gst_rate:       rate,
          cgst:           cgst_amount,
          sgst:           sgst_amount,
          igst:           igst_amount,
          total_tax:      tax_amount,
          total_value:    total_with_tax,
          interstate:     interstate,
          transaction:    transaction_type
        }
      end

      private

      def sales?
        %i[sales commission].include?(transaction_type)
      end

      def purchase?
        transaction_type == :purchase
      end
    end

    # Seeds the GST tax accounts into Plutus
    def self.seed_tax_accounts!
      TAX_ACCOUNTS.each do |_key, attrs|
        klass = attrs[:type].constantize
        klass.find_or_create_by!(name: attrs[:name])
      end
      Rails.logger.info "[PlutusTally::Gst] Seeded #{TAX_ACCOUNTS.size} GST tax accounts."
    end

    def self.rate_for_hsn(hsn_code)
      COMMODITY_RATES.dig(hsn_code.to_s, :rate) || 0.0
    end
  end
end
