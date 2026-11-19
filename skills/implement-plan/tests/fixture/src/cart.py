def add(cart, item):
    cart[item] = cart.get(item, 0) + 1
    return cart
def change(cart, item, qty):
    if qty <= 0:
        cart.pop(item, None)
    else:
        cart[item] = qty
    return cart
