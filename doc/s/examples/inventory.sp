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

action sell(stock: map of text to Item, sku: text, amount: int) -> money
    changes stock
    reject Unknown if not (sku in stock)
    reject SoldOut if stock[sku].qty < amount
    decrease stock[sku].qty by amount
    return stock[sku].price * amount

main
    let stock = map of text to Item
    add Item("A1", "Bolt", 10, 2.50) to stock at "A1"
    restock(stock, SKU, 5)
    let sold = try sell(stock, SKU, 3)
    else SoldOut
        io.print("{stock["A1"].name}: \"{stock[SKU].qty}\" left")
        return 1
    io.print("sold for {sold}")
