fmt :: import "std/fmt"

Account :: struct {
    owner:   string
    balance: int
}

withdraw :: fn(a: *Account, amount: int)
    requires amount > 0
    requires amount <= a.balance
    ensures  a.balance == old(a.balance) - amount
{
    a.balance -= amount
}

main :: fn(sys: *System) -> int {
    acct := Account.{ owner = "Ada", balance = 100 }
    withdraw(&acct, 30)
    _ = fmt.print(sys.stdout, "%: %\n", acct.owner, acct.balance)
    withdraw(&acct, 500)
    _ = fmt.print(sys.stdout, "%: %\n", acct.owner, acct.balance)
    return 0
}
