# frozen_string_literal: true

# ── PlutusTally Seeds ────────────────────────────────────────────────────────
# Run after db:migrate:
#   rails db:seed
#
# Or selectively:
#   rails runner "load Rails.root.join('db/seeds/plutus_tally.rb')"
#

puts "=== PlutusTally: Seeding Tally-compatible account structure ==="

# 1. Account Groups (Tally's 28 groups)
puts "\n[1/5] Seeding account groups..."
PlutusTally::AccountGroups.seed!

# 2. GST Tax Accounts
puts "\n[2/5] Seeding GST tax accounts..."
PlutusTally::Gst.seed_tax_accounts!

# 3. TDS Liability Accounts
puts "\n[3/5] Seeding TDS payable accounts..."
PlutusTally::Tds.seed_tds_accounts!

# 4. Core Chart of Accounts for Chilli Trading
puts "\n[4/5] Seeding chilli trading chart of accounts..."

# ── Assets ──
[
  ["Cash in Hand",           "Cash in Hand",             Plutus::Asset],
  ["APMC Bank Account",      "Bank Accounts",             Plutus::Asset],
  ["HDFC Current Account",   "Bank Accounts",             Plutus::Asset],
  ["Chilli Stock in Hand",   "Stock in Hand",             Plutus::Asset],
  ["Commission Receivable",  "Sundry Debtors",            Plutus::Asset],
  ["Advance to Farmers",     "Loans & Advances (Asset)",  Plutus::Asset],
  ["TDS Receivable",         "Deposit Assets",            Plutus::Asset],
  ["Input CGST",             "Duties & Taxes",            Plutus::Asset],
  ["Input SGST",             "Duties & Taxes",            Plutus::Asset],
  ["Input IGST",             "Duties & Taxes",            Plutus::Asset],
].each do |acct_name, group_name, klass|
  group = PlutusTally::AccountGroup.find_by(name: group_name)
  klass.find_or_create_by!(name: acct_name) do |a|
    a.plutus_tally_account_group_id = group&.id
  end
end

# ── Liabilities ──
[
  ["Sundry Creditors - Farmers",  "Sundry Creditors",  Plutus::Liability],
  ["Commission Payable",          "Current Liabilities", Plutus::Liability],
  ["APMC Market Fee Payable",     "Duties & Taxes",    Plutus::Liability],
  ["Output CGST",                 "Duties & Taxes",    Plutus::Liability],
  ["Output SGST",                 "Duties & Taxes",    Plutus::Liability],
  ["Output IGST",                 "Duties & Taxes",    Plutus::Liability],
].each do |acct_name, group_name, klass|
  group = PlutusTally::AccountGroup.find_by(name: group_name)
  klass.find_or_create_by!(name: acct_name) do |a|
    a.plutus_tally_account_group_id = group&.id
  end
end

# ── Equity ──
[
  ["Proprietor Capital",  "Capital Account",   Plutus::Equity],
  ["Retained Earnings",   "Reserves & Surplus", Plutus::Equity],
].each do |acct_name, group_name, klass|
  group = PlutusTally::AccountGroup.find_by(name: group_name)
  klass.find_or_create_by!(name: acct_name) do |a|
    a.plutus_tally_account_group_id = group&.id
  end
end

# ── Revenue ──
[
  ["Chilli Sales",          "Sales",        Plutus::Revenue],
  ["Commission Income",     "Sales",        Plutus::Revenue],
  ["Processing Income",     "Other Income", Plutus::Revenue],
].each do |acct_name, group_name, klass|
  group = PlutusTally::AccountGroup.find_by(name: group_name)
  klass.find_or_create_by!(name: acct_name) do |a|
    a.plutus_tally_account_group_id = group&.id
  end
end

# ── Expenses ──
[
  ["Purchases",              "Purchases",          Plutus::Expense],
  ["APMC Market Fee",        "Direct Expenses",    Plutus::Expense],
  ["Hamali / Labour",        "Direct Expenses",    Plutus::Expense],
  ["Transport / GTA",        "Direct Expenses",    Plutus::Expense],
  ["Weighment Charges",      "Direct Expenses",    Plutus::Expense],
  ["Office Rent",            "Indirect Expenses",  Plutus::Expense],
  ["Salaries",               "Indirect Expenses",  Plutus::Expense],
  ["Bank Charges",           "Indirect Expenses",  Plutus::Expense],
  ["Depreciation",           "Indirect Expenses",  Plutus::Expense],
].each do |acct_name, group_name, klass|
  group = PlutusTally::AccountGroup.find_by(name: group_name)
  klass.find_or_create_by!(name: acct_name) do |a|
    a.plutus_tally_account_group_id = group&.id
  end
end

# 5. Cost Centres for B·Spice
puts "\n[5/5] Seeding B·Spice cost centres..."

# By agent
%w[BTP SVK NDA].each do |agent|
  PlutusTally::CostCentre.find_or_create_by!(name: agent, category: "agent")
end

# By chilli variety
%w[Dabbi KDL Teja 5531 Rudra].each do |variety|
  PlutusTally::CostCentre.find_or_create_by!(name: variety, category: "variety")
end

puts "\n=== PlutusTally seed complete! ==="
puts "    Account Groups : #{PlutusTally::AccountGroup.count}"
puts "    Plutus Accounts: #{Plutus::Account.count}"
puts "    Cost Centres   : #{PlutusTally::CostCentre.count}"
