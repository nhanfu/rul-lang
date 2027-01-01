# The trial version of libs/auth: who calls. A user is picked by the X-User header of the request;
# there is no password and no session, so this is for trying a program on one machine only.
type Wallet = record
    balance: money

type User = record
    name: text
    role: text
    wallet: Wallet
