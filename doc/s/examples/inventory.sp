use io

const SKU = "A1"

type Item = record
    sku: text max 20
    name: text max 80
    qty: int check value >= 0
    price: money check value > 0

function line_total(stock: map of text to Item, sku: text, amount: int) -> money
    return stock[sku].price * amount

action restock(stock: map of text to Item, sku: text, amount: int)
    changes stock
    reject Unknown if not (sku in stock)
    require amount > 0 else BadAmount
    increase stock[sku].qty by amount

action sell(stock: map of text to Item, sku: text, amount: int)
    changes stock
    reject Unknown if not (sku in stock)
    reject SoldOut if stock[sku].qty < amount
    decrease stock[sku].qty by amount

main
    let stock = map of text to Item
    add Item("A1", "Bolt", 10, 2.50) to stock at "A1"
    restock(stock, SKU, 5)
    try sell(stock, SKU, 3)
    else SoldOut
        io.print("only {stock[SKU].qty} left")
    io.print("cost {line_total(stock, SKU, 3)}")
