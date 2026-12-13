"""Runs every path of TaxiBooking against Ganache (http://127.0.0.1:8545)."""
import solcx
from web3 import Web3

solcx.install_solc("0.8.19")
w3 = Web3(Web3.HTTPProvider("http://127.0.0.1:8545"))
out = solcx.compile_files(["TaxiBooking.sol"], output_values=["abi", "bin"],
                          solc_version="0.8.19", evm_version="paris")
art = next(iter(out.values()))
company, passenger, driver = w3.eth.accounts[:3]
tx = w3.eth.contract(abi=art["abi"], bytecode=art["bin"]).constructor().transact({"from": company})
c = w3.eth.contract(address=w3.eth.wait_for_transaction_receipt(tx).contractAddress, abi=art["abi"])
f = c.functions
fare = w3.to_wei(0.01, "ether")
h = w3.keccak(text="Mulhuddart->Airport|random-salt-123")
names = ["Requested", "Accepted", "Completed", "Paid", "Cancelled", "Disputed"]

def send(label, fn, who, value=0):
    try:
        r = w3.eth.wait_for_transaction_receipt(fn.transact({"from": who, "value": value}))
        print(f"OK     {label} (gas {r.gasUsed})")
    except Exception as e:
        print(f"REVERT {label}: {str(e).split(chr(39)+'reason'+chr(39)+': '+chr(39))[-1].split(chr(39))[0]}")

def book():
    send("book ride", f.bookRide(driver, h), passenger, fare)
    return f.rideCount().call()

def show(i):
    print(f"       ride {i} is {names[f.rides(i).call()[4]]}")

send("book unverified driver", f.bookRide(driver, h), passenger, fare)
send("non-company verifies driver", f.setDriver(driver, True), passenger)
send("company verifies driver", f.setDriver(driver, True), company)
send("book with zero fare", f.bookRide(driver, h), passenger)

a = book(); send("accept", f.acceptRide(a), driver); send("complete", f.completeRide(a), driver)
send("driver confirms own ride", f.confirmRide(a), driver)
send("claim before 24h", f.claimFare(a), driver)
send("passenger confirms, fare released", f.confirmRide(a), passenger); show(a)
send("double payment attempt", f.confirmRide(a), passenger)

b = book(); send("cancel and refund", f.cancelRide(b), passenger); show(b)

for pay in (True, False):
    d = book(); send("accept", f.acceptRide(d), driver); send("raise dispute", f.raiseDispute(d), passenger)
    send(f"resolve, pay driver={pay}", f.resolveDispute(d, pay), company); show(d)

e = book(); send("accept", f.acceptRide(e), driver); send("complete", f.completeRide(e), driver)
w3.provider.make_request("evm_increaseTime", [86401]); w3.provider.make_request("evm_mine", [])
send("driver claims after 24h", f.claimFare(e), driver); show(e)
