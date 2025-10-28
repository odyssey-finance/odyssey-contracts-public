# Position formulas

**A**: the deposit amount to be leveraged  
**X**: leverage factor  
**deposit**: ending deposit amount (i.e., `A * X`)  
**debt**: ending debt amount (in deposit token unit) (i.e., `A * (X - 1)`)  
**ltv**: position's debt/deposit  
**CF**: collateral factor (i.e. max ltv)  
**C**: current deposit/collateral  
**D**: current debt

## Max leverage X

`(debt + D)/(deposit + C) == CF`

=> `((A * (X - 1)) + D)/((A * X) + C) == CF`

=> `((A * (X - 1)) + D) == CF * ((A * X) + C)`

=> `(A * (X - 1)) + D == CF * ((A * X) + C)`

=> `(A * (X - 1)) + D == (CF * A * X) + (CF * C)`

=> `(A * X) - A + D == (CF * A * X) + (CF * C)`

=> `(A * X) == (CF * A * X) + (CF * C) + A - D`

=> `(A * X) - (CF * A * X) == (CF * C) + A - D`

=> `((A * X) - (CF * A * X))/X == ((CF * C) + A - D)/X`

=> `A - (CF * A) == ((CF * C) + A - D)/X`

=> `X * (A - (CF * A)) == ((CF * C) + A - D)`

=> `X == ((CF * C) + A - D) / (A - (CF * A))`

=> `MAX == ((CF * C) + A - D) / (A - (CF * A))` (w/ position)

=> `MAX == (A) / (A - (CF * A))` (w/o position, i.e. C=D=0)

=> `MAX = 1 / (1 - CF)`

Notes:

- Assuming 0% slippage;
- Doesn't consider deposits made using other collaterals;

## Get position's X factor

`X = C / (C - D)`

## Change position's X factor

**X'**: the new X value  
**A**: the amount to borrow/repay
**C**: current deposit/collateral
**D**: current debt

`A = X' * (C - D) - C`

Notes:

- If A > 0 means A is the amount to borrow
- If A < 0 means -A is the amount to repay

## Health factor

`HF = (C * CF)/D`

=> `newHF = ((C + deposit) * CF)/(D + debt)`

=> `newHF = ((C + (A * X)) * CF)/(D + (A * (X - 1)))`

Note: If `HF < 1` the position can be liquidated

## APY

**APY**: yield from deposit/collateral (e.g. 20% yearly)  
**IR**: interest rate from debt token (e.g. 10% yearly)

`profit = (deposit * APY) - (debt * IR)`

=> `profit = (A * X * APY) - (A * (X - 1) * IR)`

=> `netApy = profit/A`

# Examples

- Calculating deposit and borrow amounts for a new position leveraging $1,000 worth of collateral using 2X factor

`C = 1,000 * 2 => 2,000`
`D = 1,000 * (2 - 1) => 1,000`

- Calculating X value for an already existent position where `C = 1,500` and `D = 500`

`X = C / (C - D)`
=> `X = 1,500 / (1,500 - 500)`
=> `X = 1,500 / 1,000`
=> `X = 1.5`

- Calculating amount to borrow in order to increase above position's leverage from 1.5X to 2X

`A = X' * (C - D) - C`
=> `A = 2 * (1,500 - 500) - 1,500`
=> `A = 2 * (1,000) - 1,500`
=> `A = 2,000 - 1,500`
=> `A = 500`

- Calculating amount to repay in order to change position above from 2X back to 1.5X

`A = X' * (C - D) - C`
=> `A = 1.5 * (2,000 - 1,000) - 2,000`
=> `A = 1.5 * (1,000) - 2,000`
=> `A = 1.500 - 2,000`
=> `A = -500`
