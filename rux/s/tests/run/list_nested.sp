use io

type Product = record
    name: text
    price: money check value >= 0
    stock: int check value >= 0

type Line = record
    product: Product
    quantity: int check value > 0

type Order = record
    lines: list of Line
    total: money

action pay(order: Order)
    changes order.total, order.lines.product.stock
    reject OutOfStock if any line in order.lines: line.quantity > line.product.stock
    let due = sum line.product.price * line.quantity for line in order.lines
    set order.total = due
    for each line in order.lines
        decrease line.product.stock by line.quantity

function label(p: Product) -> text
    return "{p.name} {p.price}"

main
    let order = Order(list of Line, 0.00)
    add Line(Product("bolt", 0.25, 10), 4) to order.lines
    let nut = Product("nut", 0.10, 3)
    add Line(nut, 2) to order.lines
    try pay(order)
    else OutOfStock
        io.print("out")
    io.print("{order.total} {order.lines[0].product.stock} {order.lines[1].product.name}")
    for each line in order.lines
        let p = line.product
        io.print("{label(line.product)} x{line.quantity} left {p.stock}")
    let first = order.lines[0]
    let two = list of Line
    add first to two
    add order.lines[1] to two
    io.print("{count(two)} {two[1].product.stock}")
    set two[1].product.stock = 100
    increase two[0].quantity by 1
    io.print("{two[1].product.stock} {two[0].quantity} {order.lines[1].product.stock}")
    let copy = order
    for each line in copy.lines
        set line.product.price = line.product.price + 1.00
    io.print("{copy.lines[0].product.price} {order.lines[0].product.price}")
    set copy.lines[1].product.stock = 0 - 1
    io.print("unreachable")
