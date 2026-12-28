// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;
import {ServiceEscrow} from "../src/ServiceEscrow.sol";

interface ServiceVM {
    function deal(address account, uint256 balance) external;
    function prank(address sender) external;
    function warp(uint256 timestamp) external;
    function expectRevert() external;
}

contract OfflineSupplier {
    receive() external payable { revert("unavailable"); }
    function collect(ServiceEscrow market, address payable to) external { market.withdraw(to); }
}

contract ServiceEscrowTest {
    ServiceVM constant vm = ServiceVM(address(uint160(uint256(keccak256("hevm cheat code")))));
    address constant buyer = address(0xb01);
    address constant provider = address(0xb02);
    address constant supplier = address(0xb03);
    bytes32 constant mandate = bytes32(uint256(1));
    bytes32 constant workflow = bytes32(uint256(2));
    bytes32 constant result = bytes32(uint256(3));
    ServiceEscrow market;
    uint256 expiry;

    function setUp() public {
        vm.deal(buyer, 100000);
        market = new ServiceEscrow();
        expiry = block.timestamp + 100;
    }

    function fixture(uint256 number, uint256 stage) internal view returns (ServiceEscrow.Allocation memory) {
        return ServiceEscrow.Allocation(bytes32(number), mandate, workflow, bytes32(stage), keccak256(abi.encode(number, stage)),
            provider, supplier, stage == 1 ? 6000 : 9000, stage == 1 ? 4000 : 7000, 900, 24000, 11000, expiry);
    }

    function pair() internal view returns (ServiceEscrow.Allocation[] memory a) {
        a = new ServiceEscrow.Allocation[](2);
        a[0] = fixture(1,1);
        a[1] = fixture(2,2);
    }

    function deposit(ServiceEscrow.Allocation[] memory a, uint256 value) internal {
        vm.prank(buyer); market.fund{value:value}(a);
    }

    function offer(ServiceEscrow.Allocation memory a) internal {
        ServiceEscrow.Allocation[] memory rows = new ServiceEscrow.Allocation[](1);
        rows[0] = a;
        deposit(rows,a.reserve);
    }

    function paid(uint256 id) internal {
        vm.prank(buyer); market.accept(bytes32(id),result);
    }

    function checkFixture(bool batch) internal {
        ServiceEscrow.Allocation[] memory a = pair();
        if (batch) deposit(a,15000);
        else { offer(a[0]); offer(a[1]); }
        require(address(market).balance == 15000 && market.outstanding()==15000);
        paid(1);
        vm.expectRevert(); paid(1);
        vm.expectRevert(); market.refund(bytes32(uint256(2)));
        vm.warp(expiry);
        vm.expectRevert(); paid(2);
        market.refund(bytes32(uint256(2)));
        vm.expectRevert(); market.refund(bytes32(uint256(2)));
        expiry += 100;
        vm.expectRevert(); offer(fixture(1,2));
        vm.expectRevert(); offer(fixture(3,1));
        offer(fixture(3,2));
        vm.expectRevert(); paid(2);
        paid(3);
        require(provider.balance==9200 && supplier.balance==1800);
        require(buyer.balance==100000-24000+13000);
        require(market.outstanding()==0 && market.totalClaims()==0 && address(market).balance==0);
        (,,uint256 principal,uint256 gross)=market.budgets(buyer,mandate);
        require(principal==24000 && gross==11000);
        vm.expectRevert(); offer(fixture(4,3));
    }

    function testIndividual() external { checkFixture(false); }
    function testBatched() external { checkFixture(true); }

    function testInvalidAllocationRollsBack() external {
        ServiceEscrow.Allocation[] memory a=pair();
        a[1].share=a[1].price;
        vm.expectRevert();deposit(a,15000);
        a=pair();
        vm.expectRevert();deposit(a,14999);
        vm.expectRevert();deposit(a,15001);
        a[1].stage=a[0].stage;
        vm.expectRevert();deposit(a,15000);
        a=pair();a[1].id=a[0].id;
        vm.expectRevert();deposit(a,15000);
        require(buyer.balance==100000 && market.outstanding()==0);
        deposit(pair(),15000);
    }

    function testCeilingsNeverIncrease() external {
        ServiceEscrow.Allocation[] memory a=pair();
        offer(a[0]);
        a[1].price++;
        vm.expectRevert(); offer(a[1]);
        a[1].grossCap++;
        vm.expectRevert(); offer(a[1]);
        vm.warp(expiry);market.refund(a[0].id);expiry+=10;
        a=pair();a[1].reserve=18001;
        vm.expectRevert(); offer(a[1]);
        a[1].principalCap++;
        vm.expectRevert(); offer(a[1]);
        a[1]=fixture(2,2);
        offer(a[1]);
    }

    function testRecipientFailureIsolated() external {
        OfflineSupplier offline=new OfflineSupplier();
        ServiceEscrow.Allocation[] memory a=pair();
        a[0].supplier=address(offline);
        deposit(a,15000);
        paid(1);
        require(market.claimable(address(offline))==900 && market.totalClaims()==900);
        vm.warp(expiry);
        market.refund(a[1].id);
        require(market.outstanding()==0 && address(market).balance==900);
        vm.expectRevert(); market.withdraw(payable(supplier));
        vm.expectRevert(); offline.collect(market,payable(address(offline)));
        require(market.totalClaims()==900);
        offline.collect(market,payable(supplier));
        require(market.totalClaims()==0 && supplier.balance==900 && address(market).balance==0);
        vm.expectRevert(); offline.collect(market,payable(supplier));
    }

    function testWrongBuyerEmptyOutputAndLateWorkBlocked() external {
        ServiceEscrow.Allocation[] memory a=pair();
        deposit(a,15000);
        vm.expectRevert();market.accept(a[0].id,result);
        vm.expectRevert();vm.prank(buyer);market.accept(a[0].id,bytes32(0));
        paid(1);
        vm.warp(expiry);
        vm.expectRevert();paid(2);
        vm.expectRevert();offer(fixture(3,3));
        market.refund(a[1].id);
        require(market.obligation(a[0].id).output==result);
        require(market.state(a[1].id)==ServiceEscrow.State.Refunded);
    }
}
