use io

const DAILY_LIMIT = 5000.00

type Account = record
    id: text max 12
    owner: text max 80
    balance: money check value >= 0
    sent_today: money check value >= 0

type Transfer = record
    from: text
    to: text
    amount: money check value > 0

action transfer(accounts: map of text to Account, t: Transfer)
    changes accounts
    reject NoSuchAccount if not (t.from in accounts) or not (t.to in accounts)
    reject SameAccount if t.from == t.to
    reject Insufficient if accounts[t.from].balance < t.amount
    reject OverLimit if accounts[t.from].sent_today + t.amount > DAILY_LIMIT
    decrease accounts[t.from].balance by t.amount
    increase accounts[t.to].balance by t.amount
    increase accounts[t.from].sent_today by t.amount
    ensure accounts[t.from].balance >= 0

main
    let accounts = map of text to Account
    add Account("A", "Ana", 100.00, 0.00) to accounts at "A"
    add Account("B", "Ben", 20.00, 0.00) to accounts at "B"
    let batch = [Transfer("A", "B", 30.00), Transfer("B", "A", 500.00)]
    for each t in batch
        try transfer(accounts, t)
        else Insufficient
            io.print("{t.from} lacks funds")
        else OverLimit
            io.print("{t.from} is over the daily limit")
        else NoSuchAccount
            io.print("unknown account")
        else SameAccount
            io.print("cannot send to yourself")
