// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;
import {Market} from "../src/Market.sol";
interface Cheat {
 function prank(address) external;
 function addr(uint256) external returns(address);
 function warp(uint256) external;
 function deal(address,uint256) external;
 function expectRevert(bytes calldata) external;
 function sign(uint256,bytes32) external returns(uint8,bytes32,bytes32);
}
contract MarketTest {
 Cheat constant vm=Cheat(address(uint160(uint256(keccak256("hevm cheat code")))));
 Market m;
 address[6] r;
 uint constant gross=0.009 ether;
 uint constant share=0.003 ether;
 uint constant deposit=0.020 ether;
 uint until;
 function setUp() public {
  vm.deal(address(this),1 ether);
  for(uint i;i<6;i++)r[i]=vm.addr(100+i);
  m=new Market{value:0.20 ether}(bytes32(uint(77)),bytes32(uint(33)),r,120);
  until=block.timestamp+400;
 }
 function sig(uint i,uint price,uint n) internal returns(bytes memory){
  bytes32 t=m.ticket(r[i],price,n,until);
  (uint8 v,bytes32 a,bytes32 b)=vm.sign(100+i,keccak256(abi.encodePacked("\x19Ethereum Signed Message:\n32",t)));
  return abi.encodePacked(a,b,v);
 }
 function book() internal {
  bytes memory s=sig(1,gross,0);
  vm.prank(r[0]);m.book{value:deposit}(r[1],gross,until,s);
 }
 function delegate() internal {
  bytes memory s=sig(3,share,1);
  vm.prank(r[1]);m.delegate(r[3],share,until,s);
 }
 function ready() internal {
  book();delegate();
  bytes32[] memory l=new bytes32[](2);l[0]=l[1]=bytes32(uint(13));
  uint[] memory v=new uint[](2);v[0]=v[1]=500;
  vm.prank(r[0]);m.publish(bytes32(uint(1)),bytes32(uint(2)),l,v);
  vm.prank(r[1]);m.deliver(bytes32(uint(3)),bytes32(uint(4)));
 }
 function accept() internal {vm.prank(r[0]);m.accept(bytes32(uint(8)));}
 function testReferenceAtomicSplit() public {
  ready();uint a=r[0].balance;uint b=r[1].balance;uint c=r[3].balance;
  accept();
  require(r[0].balance==a+0.011 ether && r[1].balance==b+0.006 ether && r[3].balance==c+0.003 ether);
  require(address(m).balance==0 && m.state()==5);
 }
 function testCutoffBefore() public {
  ready();vm.warp(m.end()-1);vm.expectRevert("refund");m.refund();accept();
  vm.warp(m.end());vm.expectRevert("refund");m.refund();require(address(m).balance==0);
 }
 function testCutoffEqual() public {
  ready();vm.warp(m.end());vm.expectRevert("closed");accept();uint a=r[0].balance;
  vm.prank(r[5]);m.refund();require(r[0].balance==a+deposit && address(m).balance==0);
 }
 function testRefundFirst() public {
  ready();vm.warp(m.end()+1);m.refund();vm.expectRevert("closed");accept();
  vm.expectRevert("closed");vm.prank(r[1]);m.deliver(bytes32(uint(10)),bytes32(uint(12)));
  vm.expectRevert("refund");m.refund();
 }
 function testCancelled() public {
  bytes memory s=sig(1,gross,0);bytes32 h=m.ticket(r[1],gross,0,until);
  vm.prank(r[1]);m.cancel(h);vm.expectRevert("revoked");vm.prank(r[0]);m.book{value:deposit}(r[1],gross,until,s);
  require(address(m).balance==0);
 }
 function testNonceAndBeneficiary() public {
  bytes memory s=sig(1,gross,0);vm.expectRevert("signature");vm.prank(r[0]);m.book{value:deposit}(r[2],gross,until,s);
  s=sig(1,gross,1);vm.expectRevert("signature");vm.prank(r[0]);m.book{value:deposit}(r[1],gross,until,s);
  vm.warp(until);vm.expectRevert("stale");vm.prank(r[0]);m.book{value:deposit}(r[1],gross,until,s);
 }
 function testInstance() public {
  bytes memory s=sig(1,gross,0);Market fresh=new Market{value:0.20 ether}(bytes32(uint(78)),bytes32(uint(33)),r,120);
  vm.expectRevert("signature");vm.prank(r[0]);fresh.book{value:deposit}(r[1],gross,until,s);
 }
 function testConcurrentOrders() public {
  book();bytes memory s=sig(2,0.002 ether,0);
  vm.expectRevert("mandate");vm.prank(r[0]);m.book{value:deposit}(r[2],0.002 ether,until,s);
  require(address(m).balance==deposit&&m.gross()==gross);
 }
 function testNarrow() public {
  book();bytes memory s=sig(3,gross,1);vm.expectRevert("scope");vm.prank(r[1]);m.delegate(r[3],gross,until,s);
  delegate();bytes memory old=sig(3,share,1);s=sig(4,share,2);
  vm.prank(r[1]);m.delegate(r[4],share,until,s);vm.expectRevert("signature");vm.prank(r[1]);m.delegate(r[3],share,until,old);
  require(m.seq()==2 && m.helper()==r[4]);
 }
 function testFuzzCap(uint96 excess) public {
  uint x=0.01 ether+1+uint(excess);bytes memory s=sig(1,x,0);
  vm.expectRevert("provider");vm.prank(r[0]);m.book{value:deposit}(r[1],x,until,s);
  require(address(m).balance==0);
 }
}
