// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;
import {FundedRight} from "../src/FundedRight.sol";

interface Vm {
    function addr(uint256) external returns (address);
    function deal(address, uint256) external;
    function prank(address) external;
    function warp(uint256) external;
    function expectRevert() external;
    function sign(uint256, bytes32) external returns (uint8, bytes32, bytes32);
}

contract Recipient {
    bool public paused = true;

    function resume() external {
        paused = false;
    }

    function claim(FundedRight book, bytes32 id) external {
        book.collect(id);
    }

    receive() external payable {
        require(!paused);
    }
}

contract RightTest {
    Vm constant vm = Vm(address(uint160(uint256(keccak256("hevm cheat code")))));
    FundedRight book;
    FundedRight.Terms terms;
    bytes32 constant A = keccak256("first");
    bytes32 constant B = keccak256("second");
    bytes32 id;
    address provider = address(9001);
    uint64 deadline;

    receive() external payable {}

    function setUp() public {
        book = new FundedRight();
        terms = FundedRight.Terms(
            keccak256("project"), vm.addr(30), vm.addr(31), 3000, 3400, 300, uint64(block.timestamp + 600), true
        );
        vm.deal(provider, 10000);
        deadline = uint64(block.timestamp + 300);
        id = book.rightId(address(this), terms.agreement);
    }

    function sig(uint256 key, bytes32 digest) internal returns (bytes memory) {
        (uint8 v, bytes32 r, bytes32 s) =
            vm.sign(key, keccak256(abi.encodePacked("\x19Ethereum Signed Message:\n32", digest)));
        return abi.encodePacked(r, s, v);
    }

    function fund() internal {
        book.open{value: 6400}(terms);
    }

    function activate() internal {
        fund();
        book.accept(id, A, false, sig(31, book.reviewHash(id, A, false)));
    }

    function permit(address lp) internal returns (bytes memory) {
        return sig(30, book.saleHash(id, lp, 2800, deadline));
    }

    function sell() internal {
        activate();
        bytes memory proof = permit(provider);
        vm.prank(provider);
        book.buy{value: 2800}(id, deadline, proof);
    }

    function testFullCycle() external {
        sell();
        require(terms.enterprise.balance == 2800 && book.inspect(id).holder == provider);
        book.accept(id, B, true, sig(31, book.reviewHash(id, B, true)));
        require(terms.enterprise.balance == 6200 && book.locked() == 3000);
        vm.warp(deadline);
        vm.prank(provider);
        book.collect(id);
        require(book.locked() == 0 && provider.balance == 10200 && address(book).balance == 0);
        vm.prank(provider);
        vm.expectRevert();
        book.collect(id);
    }

    function testNoDuplicateFunding() external {
        fund();
        vm.expectRevert();
        fund();
    }

    function testNoInsufficientBacking() external {
        vm.expectRevert();
        book.open{value: 6399}(terms);
    }

    function testNoDisputedAssignment() external {
        activate();
        bytes memory proof = permit(provider);
        book.challenge(id, A);
        vm.prank(provider);
        vm.expectRevert();
        book.buy{value: 2800}(id, deadline, proof);
    }

    function testNoReassignmentOrStaleCollection() external {
        sell();
        bytes memory proof = permit(provider);
        vm.prank(provider);
        vm.expectRevert();
        book.buy{value: 2800}(id, deadline, proof);
        vm.warp(deadline);
        vm.prank(terms.enterprise);
        vm.expectRevert();
        book.collect(id);
    }

    function testNoDeliverySubstitution() external {
        fund();
        bytes memory proof = sig(31, book.reviewHash(id, A, false));
        vm.expectRevert();
        book.accept(id, B, false, proof);
        vm.expectRevert();
        book.accept(id, A, true, proof);
    }

    function testNoBuyerImpersonation() external {
        fund();
        bytes memory proof = sig(31, book.reviewHash(id, A, false));
        vm.prank(provider);
        vm.expectRevert();
        book.accept(id, A, false, proof);
    }

    function testNoUnauthorizedFinancing() external {
        activate();
        bytes memory proof = permit(provider);
        vm.expectRevert();
        book.buy{value: 2800}(id, deadline, proof);
        vm.prank(provider);
        vm.expectRevert();
        book.buy{value: 2799}(id, deadline, proof);
        vm.warp(deadline);
        vm.prank(provider);
        vm.expectRevert();
        book.buy{value: 2800}(id, deadline, proof);
    }

    function testForbiddenTransfer() external {
        terms.transferable = false;
        activate();
        bytes memory proof = permit(provider);
        vm.prank(provider);
        vm.expectRevert();
        book.buy{value: 2800}(id, deadline, proof);
    }

    function testPendingClaimSurvivesRefundAndDispute() external {
        sell();
        book.challenge(id, A);
        vm.warp(terms.expiry);
        book.refund(id);
        require(address(book).balance == 3000 && book.locked() == 3000);
        vm.prank(provider);
        vm.expectRevert();
        book.collect(id);
        vm.prank(terms.reviewer);
        book.clear(id, B);
        vm.prank(provider);
        book.collect(id);
        require(book.locked() == 0);
    }

    function testReceivableBeforeMaturityAndBlockedRecipient() external {
        Recipient lp = new Recipient();
        vm.deal(address(lp), 2800);
        activate();
        bytes memory proof = permit(address(lp));
        vm.prank(address(lp));
        book.buy{value: 2800}(id, deadline, proof);
        vm.expectRevert();
        lp.claim(book, id);
        vm.warp(deadline);
        vm.expectRevert();
        lp.claim(book, id);
        require(!book.inspect(id).collected && book.locked() == 6400);
        lp.resume();
        lp.claim(book, id);
        require(book.locked() == 3400 && address(lp).balance == 3000);
    }

    function testUnacceptedThenExpired() external {
        fund();
        bytes memory proof = permit(provider);
        vm.prank(provider);
        vm.expectRevert();
        book.buy{value: 2800}(id, deadline, proof);
        vm.warp(terms.expiry);
        book.refund(id);
        require(book.locked() == 0);
        vm.expectRevert();
        book.refund(id);
    }
}
