// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;
import {BuildEscrow} from "../src/BuildEscrow.sol";
interface TestVM {
    function deal(address,uint256) external;
    function prank(address) external;
    function warp(uint256) external;
    function expectRevert() external;
}
contract BuildEscrowTest {
    TestVM constant vm = TestVM(address(uint160(uint256(keccak256("hevm cheat code")))));
    address constant buyer = address(101);
    address constant seller = address(102);
    address constant supplier = address(103);
    bytes32 constant id = bytes32(uint256(1));
    BuildEscrow market;
    function setUp() public {
        vm.deal(address(this), 1 ether);
        market = new BuildEscrow{value:0.14 ether}(
            [buyer, seller, supplier, address(104)], [id,id,id],
            [uint256(8e15),2e15,block.timestamp + 30,block.timestamp + 120]);
    }
    function reserve() internal {
        vm.prank(buyer);
        market.reserve{value:0.02 ether}(id,id);
    }
    function testSplitOnce() public {
        reserve();
        vm.prank(seller);market.deliver(id);
        vm.expectRevert();vm.prank(buyer);market.accept(bytes32(0),id);
        vm.prank(buyer);market.accept(id,id);
        require(buyer.balance == 0.042 ether && seller.balance == 0.036 ether && supplier.balance == 0.032 ether);
        require(address(market).balance == 0);
        vm.expectRevert();vm.prank(buyer);market.accept(id,id);
        vm.warp(market.end());vm.expectRevert();market.refund();
    }
    function testLeaseAndRole() public {
        vm.expectRevert();market.reserve{value:0.02 ether}(id,id);
        vm.expectRevert();vm.prank(buyer);market.reserve{value:0.02 ether}(id,bytes32(0));
        vm.warp(market.until());vm.expectRevert();reserve();
    }
    function testInvalidOutputAndPermissionlessReturn() public {
        reserve();
        vm.expectRevert();market.deliver(id);
        vm.prank(seller);market.deliver(id);
        vm.expectRevert();market.refund();
        vm.warp(market.end());
        vm.expectRevert();vm.prank(buyer);market.accept(id,id);
        market.refund();
        require(buyer.balance == 0.05 ether && address(market).balance == 0);
        vm.expectRevert();market.refund();
    }
}
