# the core of doc/s/examples/shop.sp (types, functions, actions and their ai holes, filled) without
# its web layer; User and Wallet come from libs in the example
use io

type Wallet = record
    balance: money

type Product = record
    name: text
    price: money check value >= 0
    stock: int check value >= 0

type Line = record
    product: Product
    quantity: int check value > 0

type OrderStatus = Draft | Paid | Cancelled

type Order = record
    owner: text
    lines: list of Line check count(value) > 0
    status: OrderStatus
    total: money

function quantity_of(order: Order, product: Product) -> int
    return ai "total quantity of this product over all lines of the order" using order, product

action pay(order: Order, wallet: Wallet)
    changes order.status, order.total, order.lines.product.stock, wallet.balance
    note "stock is checked per product, so two lines of one product count together"
    reject NotDraft      if order.status != Draft
    reject OutOfStock    if any line in order.lines: quantity_of(order, line.product) > line.product.stock
    let due = sum line.product.price * line.quantity for line in order.lines
    reject NotEnoughCash if wallet.balance < due
    set order.total = due
    for each line in order.lines
        decrease line.product.stock by line.quantity
    decrease wallet.balance by due
    set order.status = Paid

action apply_discount(order: Order)
    changes order.total
    if count(order.lines) >= 3
        ai do "take 10% of the cheapest line off the total" using order.lines changes order.total
    ensure order.total >= 0 else NegativeTotal
    ensure order.total <= old order.total else Increased

main
    let order = Order("an", [Line(Product("tea", 2.50, 10), 3), Line(Product("cake", 4.00, 5), 2), Line(Product("tea", 2.50, 10), 1)], Draft, 0.00)
    let w = Wallet(10.00)
    try pay(order, w)
    else NotEnoughCash
        io.print("not enough cash")
    set w.balance = 100.00
    try pay(order, w)
    io.print("{order.total} {w.balance} {order.lines[0].product.stock} {order.lines[1].product.stock}")
    try pay(order, w)
    else NotDraft
        io.print("already paid")
    try apply_discount(order)
    io.print("{order.total}")

fill "total quantity of this product over all lines of the order"
    let n = 0
    for each line in order.lines
        if line.product.name == product.name
            increase n by line.quantity
    return n

fill "take 10% of the cheapest line off the total"
    let cheapest = order.total
    for each line in order.lines
        if line.product.price * line.quantity < cheapest
            set cheapest = line.product.price * line.quantity
    decrease order.total by cheapest / 10
