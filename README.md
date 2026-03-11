# PlutusTally

> Tally-compatible extensions for the [Plutus](https://github.com/mbulat/plutus) double-entry accounting gem.
> Designed for Indian commodity/agri-trading businesses, especially Byadgi chilli market operations.

---

## What This Adds to Plutus

| Feature | Tally Equivalent | Status |
|---|---|---|
| Account Group hierarchy (28 groups) | Groups | ✅ |
| Typed Vouchers (Sales/Purchase/Receipt/Payment/Journal/Contra/DN/CN) | Voucher Types | ✅ |
| GST Engine (CGST/SGST/IGST auto-split) | GST Module | ✅ |
| Party Ledgers (Sundry Debtors/Creditors) | Party Ledgers | ✅ |
| Cost Centres (by agent, variety, godown) | Cost Centres | ✅ |
| Inventory / Stock Module (inward/outward) | Stock Items + Godowns | ✅ |
| Bank Reconciliation | BRS | ✅ |
| TDS (194H commission, 194C contractor) | TDS Module | ✅ |
| Reports (P&L, Balance Sheet, GSTR-1, BRS, Ageing) | Reports | ✅ |

---

## Installation

```ruby
# Gemfile
gem 'plutus'
gem 'plutus_tally', path: 'vendor/gems/plutus_tally'  # or GitHub path
```

```bash
bundle install
rails plutus_tally:install:migrations
rails db:migrate
rails runner "load Rails.root.join('db/seeds/plutus_tally.rb')"
```

---

## Usage

### 1. Account Groups

```ruby
# All accounts are now grouped like Tally
cash = Plutus::Asset.find_by(name: "Cash in Hand")
cash.account_group.name           # => "Cash in Hand"
cash.account_group.ancestry_path  # => "Balance Sheet > Current Assets > Cash in Hand"

# Group-level balance
group = PlutusTally::AccountGroup.find_by(name: "Sundry Debtors")
group.balance  # => total balance across all debtor accounts
```

### 2. Voucher Types

```ruby
# Sales voucher (chilli lot sold)
entry = Plutus::Entry.build_sales(
  description:    "Lot #42 — Dabbi 50 qtl",
  party:          buyer,                    # your Buyer model
  sales_account:  "Chilli Sales",
  debtor_account: "Sundar Traders",
  amount:         1_20_000,
  gst_rate:       5.0,
  interstate:     false,
  hsn_code:       "0904",
  cost_centre:    PlutusTally::CostCentre.find_by(name: "Dabbi"),
  date:           Date.today
)
entry.save!

# Purchase voucher (bought from farmer)
entry = Plutus::Entry.build_purchase(
  description:      "Purchased 50 qtl Dabbi from Ramesh",
  party:            farmer,
  purchase_account: "Purchases",
  creditor_account: "Ramesh Patil",
  amount:           90_000,
  gst_rate:         0,    # farm-gate purchase: GST exempt
  hsn_code:         "0904"
)
entry.save!

# Receipt voucher (buyer pays)
Plutus::Entry.build_receipt(
  description:        "Receipt from Sundar Traders — Lot #42",
  party:              buyer,
  bank_or_cash_account: "APMC Bank Account",
  debtor_account:     "Sundar Traders",
  amount:             1_26_000,
  reconciled:         false
).save!

# Payment with TDS (commission agent)
Plutus::Entry.build_payment(
  description:          "Commission payment to SVK — March",
  party:                agent,
  bank_or_cash_account: "HDFC Current Account",
  creditor_account:     "SVK Commission",
  amount:               25_000,
  tds_section:          :sec_194h   # auto-deducts 10% TDS if > ₹15,000
).save!

# Contra (cash to bank)
Plutus::Entry.build_contra(
  description:  "Cash deposited to HDFC",
  from_account: "Cash in Hand",
  to_account:   "HDFC Current Account",
  amount:       50_000
).save!
```

### 3. GST Engine

```ruby
gst = PlutusTally::Gst::Calculator.new(
  amount:           1_00_000,
  rate:             5.0,
  transaction_type: :sales,
  interstate:       false,      # true = IGST; false = CGST+SGST
  hsn_code:         "0904"
)

gst.cgst_amount    # => 2500.0
gst.sgst_amount    # => 2500.0
gst.igst_amount    # => 0
gst.total_with_tax # => 105000.0
gst.summary        # => { hsn_code:, taxable_amount:, gst_rate:, ... }

# HSN-based rate lookup
PlutusTally::Gst.rate_for_hsn("0904")  # => 5.0 (Chilli)
```

### 4. Inventory / Stock Module

```ruby
# Create stock master for a chilli variety
dabbi = PlutusTally::InventoryItem.create!(
  stock_item:  "Dabbi",
  stock_group: "Byadgi Chilli",
  unit:        "Quintal",
  hsn_code:    "0904",
  gst_rate:    5.0
)

# Record inward (farmer arrival) — auto-posts Plutus Purchase entry
dabbi.record_inward!(
  quantity:         50,
  rate_per_unit:    4200,
  batch:            "LOT-2024-042",
  godown:           "APMC Yard A",
  party:            farmer,
  date:             Date.today,
  cost_centre:      PlutusTally::CostCentre.find_by(name: "Dabbi")
)

# Record outward (sale) — auto-posts Plutus Sales entry
dabbi.record_outward!(
  quantity:         40,
  rate_per_unit:    5100,
  batch:            "LOT-2024-042",
  godown:           "APMC Yard A",
  party:            buyer,
  gst_rate:         5.0,
  interstate:       false
)

dabbi.quantity_on_hand  # => 10 quintals
dabbi.value_on_hand     # => approx ₹42,000
dabbi.stock_summary
```

### 5. TDS

```ruby
tds = PlutusTally::Tds::Calculator.new(
  party_name: "SVK Traders",
  amount:     25_000,
  section:    :sec_194h   # Commission agent
)

tds.applicable?   # => true (₹25,000 > ₹15,000 threshold)
tds.tds_amount    # => 2500.0
tds.net_payable   # => 22500.0
tds.summary       # => { party:, section:, gross:, tds_rate:, ... }
```

### 6. Reports

```ruby
# Trial Balance
PlutusTally::Reports.trial_balance(from_date: "2024-04-01", to_date: "2025-03-31")

# Profit & Loss
PlutusTally::Reports.profit_and_loss(
  from_date: Date.new(2024, 4, 1),
  to_date:   Date.new(2025, 3, 31)
)

# Balance Sheet
PlutusTally::Reports.balance_sheet(as_of: Date.today)

# Cost Centre P&L (agent-wise or variety-wise)
PlutusTally::Reports.cost_centre_pl(cost_centre_name: "BTP",
                                     from_date: "2025-01-01",
                                     to_date:   "2025-03-31")

# Debtors Outstanding with Ageing
PlutusTally::Reports.debtors_outstanding(as_of: Date.today)

# GSTR-1 Summary
PlutusTally::Reports.gstr1_summary(from_date: "2025-01-01", to_date: "2025-01-31")

# Bank Reconciliation
PlutusTally::Reports.bank_reconciliation(
  bank_account_name: "APMC Bank Account",
  as_of: Date.today
)

# TDS Payable Summary
PlutusTally::Reports.tds_payable_summary(from_date: "2025-01-01", to_date: "2025-03-31")
```

### 7. Bank Reconciliation

```ruby
# Mark an entry as reconciled against bank statement
entry = Plutus::Entry.find(42)
entry.reconcile!(bank_date: Date.today, bank_reference: "UTR12345678")

# Get unreconciled entries for BRS
Plutus::Entry.unreconciled.by_voucher("Receipt").in_period("2025-01-01", "2025-01-31")
```

### 8. Cost Centres (Agent / Variety P&L)

```ruby
# Built-in cost centres after seeding: BTP, SVK, NDA (agents) + Dabbi, KDL, Teja, 5531, Rudra (varieties)
btp = PlutusTally::CostCentre.find_by(name: "BTP")
btp.profit_and_loss(from_date: "2025-01-01", to_date: "2025-03-31")
# => { net_profit: ..., income: ..., expenses: ... }
```

---

## B·Spice Integration Pattern

```
Arrival recorded in B·Spice
        ↓
InventoryItem#record_inward!
        ↓
Plutus Purchase Entry (auto)          StockMovement (lot tracking)
        ↓
Sale confirmed in B·Spice
        ↓
InventoryItem#record_outward!
        ↓
Plutus Sales Entry (auto)             GST lines (auto)
        ↓
Reports::profit_and_loss  →  Live P&L by variety / agent
Reports::gstr1_summary    →  Monthly GST filing data
Reports::debtors_outstanding → Outstanding from buyers
```

---

## Phased Build Status

- [x] Phase 1 — Account Groups + Voucher Types
- [x] Phase 2 — Party Ledgers (Sundry Debtors/Creditors)
- [x] Phase 3 — Inventory sync (arrivals → stock entries)
- [x] Phase 4 — GST engine (CGST/SGST/IGST)
- [x] Phase 5 — Cost Centres (agent/variety P&L)
- [x] Phase 6 — Bank Reconciliation + TDS

---

## License

MIT — B T Patil OPC Private Limited
