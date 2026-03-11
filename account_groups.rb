# frozen_string_literal: true

module PlutusTally
  # Mirrors Tally's 28 pre-defined account groups with parent-child hierarchy.
  # Each group maps to a Plutus account type (Asset/Liability/Equity/Revenue/Expense).
  #
  # Usage:
  #   PlutusTally::AccountGroups.seed!   # run once after db:migrate
  #
  module AccountGroups
    # Structure: [name, parent_name, plutus_type, nature]
    # nature: :debit_normal | :credit_normal
    GROUPS = [
      # ── Primary groups (no parent) ──────────────────────────────────────
      ["Capital Account",          nil,                     "Plutus::Equity",   :credit_normal],
      ["Loans (Liability)",        nil,                     "Plutus::Liability", :credit_normal],
      ["Current Liabilities",      nil,                     "Plutus::Liability", :credit_normal],
      ["Fixed Assets",             nil,                     "Plutus::Asset",    :debit_normal],
      ["Investments",              nil,                     "Plutus::Asset",    :debit_normal],
      ["Current Assets",           nil,                     "Plutus::Asset",    :debit_normal],
      ["Income / Revenue",         nil,                     "Plutus::Revenue",  :credit_normal],
      ["Expenses (Direct)",        nil,                     "Plutus::Expense",  :debit_normal],
      ["Expenses (Indirect)",      nil,                     "Plutus::Expense",  :debit_normal],

      # ── Capital sub-groups ───────────────────────────────────────────────
      ["Reserves & Surplus",       "Capital Account",       "Plutus::Equity",   :credit_normal],
      ["Partners Capital",         "Capital Account",       "Plutus::Equity",   :credit_normal],

      # ── Loan sub-groups ──────────────────────────────────────────────────
      ["Secured Loans",            "Loans (Liability)",     "Plutus::Liability", :credit_normal],
      ["Unsecured Loans",          "Loans (Liability)",     "Plutus::Liability", :credit_normal],
      ["Loans & Advances (Liab)",  "Loans (Liability)",     "Plutus::Liability", :credit_normal],

      # ── Current Liabilities sub-groups ───────────────────────────────────
      ["Sundry Creditors",         "Current Liabilities",   "Plutus::Liability", :credit_normal],
      ["Duties & Taxes",           "Current Liabilities",   "Plutus::Liability", :credit_normal],
      ["Provisions",               "Current Liabilities",   "Plutus::Liability", :credit_normal],
      ["Advance from Customers",   "Current Liabilities",   "Plutus::Liability", :credit_normal],

      # ── Current Assets sub-groups ─────────────────────────────────────────
      ["Sundry Debtors",           "Current Assets",        "Plutus::Asset",    :debit_normal],
      ["Stock in Hand",            "Current Assets",        "Plutus::Asset",    :debit_normal],
      ["Cash in Hand",             "Current Assets",        "Plutus::Asset",    :debit_normal],
      ["Bank Accounts",            "Current Assets",        "Plutus::Asset",    :debit_normal],
      ["Loans & Advances (Asset)", "Current Assets",        "Plutus::Asset",    :debit_normal],
      ["Deposit Assets",           "Current Assets",        "Plutus::Asset",    :debit_normal],
      ["Prepaid Expenses",         "Current Assets",        "Plutus::Asset",    :debit_normal],

      # ── Income sub-groups ────────────────────────────────────────────────
      ["Sales",                    "Income / Revenue",      "Plutus::Revenue",  :credit_normal],
      ["Other Income",             "Income / Revenue",      "Plutus::Revenue",  :credit_normal],

      # ── Direct Expense sub-groups ────────────────────────────────────────
      ["Purchases",                "Expenses (Direct)",     "Plutus::Expense",  :debit_normal],
      ["Direct Expenses",          "Expenses (Direct)",     "Plutus::Expense",  :debit_normal],

      # ── Indirect Expense sub-groups ──────────────────────────────────────
      ["Indirect Expenses",        "Expenses (Indirect)",   "Plutus::Expense",  :debit_normal],
    ].freeze

    def self.seed!
      # First pass: create groups without parents
      GROUPS.each do |name, parent_name, _type, _nature|
        next if parent_name.present?
        PlutusTally::AccountGroup.find_or_create_by!(name: name)
      end

      # Second pass: create groups with parents
      GROUPS.each do |name, parent_name, _type, _nature|
        next unless parent_name.present?
        parent = PlutusTally::AccountGroup.find_by!(name: parent_name)
        PlutusTally::AccountGroup.find_or_create_by!(name: name) do |g|
          g.parent = parent
        end
      end

      Rails.logger.info "[PlutusTally] Seeded #{GROUPS.size} account groups."
    end

    # Returns the Plutus account type string for a given group name
    def self.plutus_type_for(group_name)
      row = GROUPS.find { |name, *| name == group_name }
      row ? row[2] : "Plutus::Asset"
    end
  end
end
