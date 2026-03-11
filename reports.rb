# frozen_string_literal: true

module PlutusTally
  # Reports
  # ───────
  # Tally-style financial reports built on top of Plutus account balances.
  #
  # All reports accept optional from_date / to_date and tenant arguments.
  #
  module Reports
    # ── Trial Balance ────────────────────────────────────────────────────────
    def self.trial_balance(from_date: nil, to_date: nil)
      opts = date_opts(from_date, to_date)
      accounts = Plutus::Account.all.includes(:account_group)

      rows = accounts.map do |acct|
        bal = acct.balance(**opts)
        {
          group:        acct.account_group&.name || "Ungrouped",
          account:      acct.name,
          type:         acct.type,
          debit:        bal.positive? ? bal : 0,
          credit:       bal.negative? ? bal.abs : 0,
        }
      end

      {
        title:        "Trial Balance",
        as_of:        to_date || Date.today,
        rows:         rows,
        total_debit:  rows.sum { |r| r[:debit] },
        total_credit: rows.sum { |r| r[:credit] },
      }
    end

    # ── Profit & Loss ────────────────────────────────────────────────────────
    def self.profit_and_loss(from_date: Date.today.beginning_of_month, to_date: Date.today)
      opts = date_opts(from_date, to_date)

      income   = Plutus::Revenue.all.sum { |a| a.balance(**opts) }
      expenses = Plutus::Expense.all.sum { |a| a.balance(**opts) }
      net      = income - expenses

      {
        title:      "Profit & Loss",
        period:     "#{from_date} to #{to_date}",
        income:     group_balances(Plutus::Revenue, opts),
        expenses:   group_balances(Plutus::Expense, opts),
        total_income:   income,
        total_expenses: expenses,
        net_profit:     net,
        profit?:        net >= 0,
      }
    end

    # ── Balance Sheet ─────────────────────────────────────────────────────────
    def self.balance_sheet(as_of: Date.today)
      opts = { to_date: as_of.to_s }

      assets      = group_balances(Plutus::Asset,     opts)
      liabilities = group_balances(Plutus::Liability, opts)
      equity      = group_balances(Plutus::Equity,    opts)

      retained = Plutus::Revenue.all.sum { |a| a.balance(**opts) } -
                 Plutus::Expense.all.sum { |a| a.balance(**opts) }

      {
        title:              "Balance Sheet",
        as_of:              as_of,
        assets:             assets,
        liabilities:        liabilities,
        equity:             equity,
        retained_earnings:  retained,
        total_assets:       assets.sum { |r| r[:balance] },
        total_liabilities:  liabilities.sum { |r| r[:balance] },
        total_equity:       equity.sum { |r| r[:balance] } + retained,
      }
    end

    # ── Cost Centre P&L ───────────────────────────────────────────────────────
    # Slice P&L by agent or variety (BTP / SVK / NDA or Dabbi / KDL / Teja)
    def self.cost_centre_pl(cost_centre_name:, from_date: Date.today.beginning_of_month, to_date: Date.today)
      cc = PlutusTally::CostCentre.find_by!(name: cost_centre_name)

      entry_ids = Plutus::Entry
                    .where(plutus_tally_cost_centre_id: cc.id)
                    .in_period(from_date, to_date)
                    .pluck(:id)

      amounts = Plutus::Amount.where(entry_id: entry_ids).includes(:account, :entry)

      income   = amounts.select { |a| a.account.is_a?(Plutus::Revenue) }.sum(&:amount)
      expenses = amounts.select { |a| a.account.is_a?(Plutus::Expense) }.sum(&:amount)

      {
        title:       "Cost Centre P&L — #{cost_centre_name}",
        period:      "#{from_date} to #{to_date}",
        income:      income,
        expenses:    expenses,
        net_profit:  income - expenses,
      }
    end

    # ── Sundry Debtors Outstanding ────────────────────────────────────────────
    def self.debtors_outstanding(as_of: Date.today)
      opts = { to_date: as_of.to_s }
      Plutus::Account.sundry_debtors.map do |acct|
        bal = acct.balance(**opts)
        next if bal.zero?
        {
          party:      acct.party&.name || acct.name,
          account:    acct.name,
          balance:    bal,
          ageing:     acct.ageing_analysis(as_of: as_of),
        }
      end.compact
    end

    # ── Sundry Creditors Outstanding ──────────────────────────────────────────
    def self.creditors_outstanding(as_of: Date.today)
      opts = { to_date: as_of.to_s }
      Plutus::Account.sundry_creditors.map do |acct|
        bal = acct.balance(**opts)
        next if bal.zero?
        {
          party:   acct.party&.name || acct.name,
          account: acct.name,
          balance: bal,
          ageing:  acct.ageing_analysis(as_of: as_of),
        }
      end.compact
    end

    # ── GSTR-1 Summary (Outward Supplies) ────────────────────────────────────
    # Groups sales entries by interstate/intrastate and tax rate for filing
    def self.gstr1_summary(from_date:, to_date:)
      sales_entries = Plutus::Entry
                        .by_voucher("Sales")
                        .in_period(from_date, to_date)
                        .includes(:party, amounts: :account)

      rows = sales_entries.map do |entry|
        tax_amount = entry.amounts
                         .select { |a| a.account.name.include?("Output") }
                         .sum(&:amount)
        taxable = entry.amounts
                       .select { |a| a.account.is_a?(Plutus::Revenue) }
                       .sum(&:amount)

        {
          date:            entry.date,
          voucher_number:  entry.reference_number,
          party:           entry.party&.name,
          gstin:           entry.party.try(:gstin),
          taxable_value:   taxable,
          tax_amount:      tax_amount,
          total:           taxable + tax_amount,
          interstate:      entry.try(:interstate),
        }
      end

      {
        title:         "GSTR-1 — Outward Supplies Summary",
        period:        "#{from_date} to #{to_date}",
        rows:          rows,
        total_taxable: rows.sum { |r| r[:taxable_value] },
        total_tax:     rows.sum { |r| r[:tax_amount] },
        grand_total:   rows.sum { |r| r[:total] },
      }
    end

    # ── Bank Reconciliation Statement ─────────────────────────────────────────
    def self.bank_reconciliation(bank_account_name:, as_of: Date.today)
      bank_acct = Plutus::Account.find_by!(name: bank_account_name)

      all_entries = Plutus::Entry
                      .joins(:amounts)
                      .merge(Plutus::Amount.where(account: bank_acct))
                      .where("plutus_entries.date <= ?", as_of)

      reconciled   = all_entries.reconciled
      unreconciled = all_entries.unreconciled

      {
        title:                 "Bank Reconciliation Statement",
        bank_account:          bank_account_name,
        as_of:                 as_of,
        book_balance:          bank_acct.balance(to_date: as_of.to_s),
        reconciled_entries:    reconciled.count,
        unreconciled_entries:  unreconciled.map { |e|
          { date: e.date, description: e.description, reference: e.reference_number }
        },
      }
    end

    # ── TDS Payable Summary ───────────────────────────────────────────────────
    def self.tds_payable_summary(from_date:, to_date:)
      opts = date_opts(from_date, to_date)

      Plutus::Account
        .duties_and_taxes
        .where("name LIKE ?", "TDS Payable%")
        .map do |acct|
          bal = acct.balance(**opts)
          { section: acct.name, amount_payable: bal } if bal.positive?
        end.compact
    end

    private

    def self.group_balances(klass, opts)
      klass.all.includes(:account_group).map do |acct|
        bal = acct.balance(**opts)
        {
          group:   acct.account_group&.name || "Ungrouped",
          account: acct.name,
          balance: bal,
        }
      end.select { |r| r[:balance].nonzero? }
    end

    def self.date_opts(from_date, to_date)
      opts = {}
      opts[:from_date] = from_date.to_s if from_date
      opts[:to_date]   = to_date.to_s   if to_date
      opts
    end
  end
end
