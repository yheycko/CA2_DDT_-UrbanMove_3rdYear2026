// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

/// UrbanMove prototype: fare held in escrow, released when the ride is confirmed.
contract TaxiBooking {
    enum Status { Requested, Accepted, Completed, Paid, Cancelled, Disputed }
    struct Ride { address passenger; address driver; uint256 fare; bytes32 journeyHash; Status status; uint256 completedAt; }

    address public immutable company;
    uint256 public constant CONFIRM_WINDOW = 1 days;
    uint256 public rideCount;
    mapping(address => bool) public verifiedDriver;
    mapping(uint256 => Ride) public rides;

    event DriverStatus(address indexed driver, bool verified);
    event RideStatus(uint256 indexed id, Status status);

    constructor() { company = msg.sender; }

    modifier onlyCompany() { require(msg.sender == company, "Only company"); _; }
    modifier onlyPassenger(uint256 id) { require(msg.sender == rides[id].passenger, "Only passenger"); _; }
    modifier onlyDriver(uint256 id) { require(msg.sender == rides[id].driver, "Only driver"); _; }
    modifier inStatus(uint256 id, Status s) { require(rides[id].status == s, "Wrong status"); _; }

    function setDriver(address driver, bool ok) external onlyCompany {
        verifiedDriver[driver] = ok;
        emit DriverStatus(driver, ok);
    }

    // journeyHash: salted hash of off-chain journey details. No personal data in clear on-chain.
    function bookRide(address driver, bytes32 journeyHash) external payable returns (uint256 id) {
        require(verifiedDriver[driver], "Driver not verified");
        require(driver != msg.sender, "Driver cannot book self");
        require(msg.value > 0, "Fare required");
        id = ++rideCount;
        rides[id] = Ride(msg.sender, driver, msg.value, journeyHash, Status.Requested, 0);
        emit RideStatus(id, Status.Requested);
    }

    function acceptRide(uint256 id) external onlyDriver(id) inStatus(id, Status.Requested) {
        require(verifiedDriver[msg.sender], "Driver not verified");
        _set(id, Status.Accepted);
    }

    function cancelRide(uint256 id) external onlyPassenger(id) inStatus(id, Status.Requested) {
        _set(id, Status.Cancelled);
        _pay(rides[id].passenger, rides[id].fare);
    }

    function completeRide(uint256 id) external onlyDriver(id) inStatus(id, Status.Accepted) {
        rides[id].completedAt = block.timestamp;
        _set(id, Status.Completed);
    }

    function confirmRide(uint256 id) external onlyPassenger(id) inStatus(id, Status.Completed) {
        _release(id);
    }

    // Protects the driver if the passenger never confirms.
    function claimFare(uint256 id) external onlyDriver(id) inStatus(id, Status.Completed) {
        require(block.timestamp >= rides[id].completedAt + CONFIRM_WINDOW, "Too early");
        _release(id);
    }

    // Also covers a driver who accepts but never completes.
    function raiseDispute(uint256 id) external onlyPassenger(id) {
        Status s = rides[id].status;
        require(s == Status.Accepted || s == Status.Completed, "Wrong status");
        _set(id, Status.Disputed);
    }

    function resolveDispute(uint256 id, bool payDriver) external onlyCompany inStatus(id, Status.Disputed) {
        if (payDriver) { _release(id); }
        else { _set(id, Status.Cancelled); _pay(rides[id].passenger, rides[id].fare); }
    }

    function _release(uint256 id) private {
        _set(id, Status.Paid);              // state changes before the transfer (re-entrancy safety)
        _pay(rides[id].driver, rides[id].fare);
    }

    function _set(uint256 id, Status s) private { rides[id].status = s; emit RideStatus(id, s); }

    function _pay(address to, uint256 amount) private {
        (bool ok, ) = payable(to).call{value: amount}("");
        require(ok, "Transfer failed");
    }
}
