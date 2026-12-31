// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {Scenario} from "./OutcomeEscrow.t.sol";
import {OutcomeEscrow} from "../src/OutcomeEscrow.sol";

contract TestRelayBoundary is Scenario {
    function setUp() public {
        init();
    }

    function testOneSuccessfulOrderCanFillOneSecondBeforeCutoff() public {
        bytes32[] memory a = ids(1, 1);
        fund(a, true);
        child(a);
        vm.warp(cutoff - 1);
        earn(a);
        relay(a);
        require(vm.addr(8).balance == 50 * U && role[1].balance == 10 ether + 460 * U);
        require(desk.pending() == 0 && desk.escrowWei() == 0);
        vm.expectRevert();
        desk.exit(a[0]);
    }

    function testLateProofCannotEarnFeesAndChildIsNeverClawedBack() public {
        bytes32[] memory a = ids(1, 1);
        fund(a, true);
        child(a);
        (OutcomeEscrow.Verdict[] memory v, uint256 total) = attest(a);
        vm.warp(cutoff);
        vm.prank(role[1]);
        vm.expectRevert();
        desk.deliver{value: total}(v);
        desk.exit(a[0]);
        require(role[0].balance == 10 ether && role[4].balance == 10 ether + 100 * U);
        require(role[5].balance == 10 ether && vm.addr(8).balance == 0 && desk.pending() == 0);
    }

    function testVerifierDisagreementThenCorrectedAwardSurvivesBuyerSilence() public {
        bytes32[] memory a = ids(1, 1);
        fund(a, true);
        child(a);
        (OutcomeEscrow.Verdict[] memory v, uint256 total) = attest(a);
        // The customer has already approved this exact statement and goes offline.
        bytes memory accepted = v[0].reviewApproval;
        v[0].reviewApproval = sign(desk.approval(a[0], v[0].root, OutcomeEscrow.Outcome.Rejection), 6);
        vm.prank(role[1]);
        vm.expectRevert();
        desk.deliver{value: total}(v);
        require(desk.escrowWei() == 1760 * U && role[5].balance == 10 ether);
        v[0].reviewApproval = accepted;
        vm.prank(role[1]);
        desk.deliver{value: total}(v);
        vm.warp(cutoff);
        vm.expectRevert();
        relay(a);
        vm.prank(role[1]);
        desk.exit(a[0]);
        require(role[1].balance == 10 ether + 510 * U && role[5].balance == 10 ether + 120 * U);
        require(vm.addr(8).balance == 0 && desk.escrowWei() == 0);
    }

    function testMissingCommitmentCannotEarnAutomaticApproval() public {
        bytes32[] memory a = ids(4, 1);
        fund(a, true);
        (OutcomeEscrow.Verdict[] memory v, uint256 total) = attest(a);
        v[0].root = 0;
        bytes32 digest = desk.approval(a[0], 0, v[0].outcome);
        v[0].buyerApproval = sign(digest, 1);
        v[0].reviewApproval = sign(digest, 6);
        vm.prank(role[1]);
        vm.expectRevert();
        desk.deliver{value: total}(v);
        require(desk.escrowWei() == 1790 * U);
        vm.warp(cutoff);
        desk.exit(a[0]);
        require(role[0].balance == 10 ether && desk.pending() == 0);
    }
}
