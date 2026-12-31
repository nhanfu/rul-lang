use auth from "libs/auth"
use db from "libs/db"

type Product = record
    name: text
    price: money check value >= 0
    stock: int check value >= 0

type Line = record
    product: Product
    quantity: int check value > 0

type OrderStatus = Draft | Paid | Cancelled

type Order = record
    owner: User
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

role Customer
role Staff
allow Customer to pay if order.owner == auth.caller()
allow Staff to apply_discount

every endpoint
    with auth.require_login()
    with auth.limit(60, auth.caller())

every action changing wallet
    with db.transaction()

endpoint POST /orders/{order}/pay runs pay(order, auth.caller().wallet)
endpoint POST /orders/{order}/discount runs apply_discount(order)
