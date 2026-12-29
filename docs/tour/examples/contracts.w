fmt :: import "std/fmt"

Account :: struct { balance: int }

withdraw :: fn(a: *Account, amount: int)
    requires amount > 0
    requires amount <= a.balance
    ensures  a.balance == old(a.balance) - amount
{
    a.balance -= amount
}

main :: fn(sys: *System) -> int {
    acct := Account.{ balance = 100 }
    withdraw(&acct, 30)
    _ = fmt.print(sys.stdout, "balance %\n", acct.balance)
    withdraw(&acct, 500)
    return 0
}
