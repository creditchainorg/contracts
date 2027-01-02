// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

function until() view returns (uint64) {
    return uint64(block.timestamp + 60);
}

import {Governance} from "../src/Governance.sol";

interface TestClock {
    function addr(uint256 id) external returns (address);
    function deal(address who, uint256 weiAmount) external;
    function prank(address who) external;
    function roll(uint256 height) external;
    function expectRevert() external;
    function sign(uint256 id, bytes32 message) external returns (uint8, bytes32, bytes32);
}

contract GovernanceTest {
    TestClock internal constant vm = TestClock(address(uint160(uint256(keccak256("hevm cheat code")))));
    Governance g;
    uint256 constant U = 1e12;
    bytes32 constant CP = keccak256("test checkpoint");
    bytes32 d;
    address[10] a;
    uint8[2] council = [7, 9];

    function setUp() public {
        for (uint256 i; i < 10; ++i) {
            a[i] = vm.addr(i + 1);
        }
        a[5] = address(0);
        g = new Governance(keccak256("lab"), keccak256("new release"), uint64(block.timestamp + 900), a);
        d = g.domain();
        a[5] = vm.addr(6);
        vm.deal(a[0], 1007 * U);
        bytes[4] memory approvals;
        for (uint8 i; i < 4; ++i) {
            approvals[i] = approval(i, g.admission(bytes32(uint256(71)), until()));
        }
        vm.prank(a[0]);
        g.fund{value: 1000 * U}(d, bytes32(uint256(71)), until(), approvals);
        vm.prank(a[0]);
        g.vest(d);
        g.withdraw(d, 2);
    }

    function approval(uint8 who, bytes32 h) internal returns (bytes memory) {
        (uint8 v, bytes32 r, bytes32 s) =
            vm.sign(who + 1, keccak256(abi.encodePacked("\x19Ethereum Signed Message:\n32", h)));
        return abi.encodePacked(r, s, v);
    }

    function signatures(string memory purpose, uint8 epoch, uint8 target, uint8 n) internal returns (bytes[] memory p) {
        p = new bytes[](n);
        bytes32 h = g.ballot(purpose, epoch, CP, a[target]);
        p[0] = approval(0, h);
        p[1] = approval(7, h);
        p[2] = approval(9, h);
        if (n == 4) p[3] = approval(target, h);
        if (n == 6) {
            for (uint8 i = 2; i <= 4; ++i) {
                p[i + 1] = approval(i, h);
            }
        }
    }

    function propose() internal {
        bytes[] memory sigs = signatures("publish32@5/old7", 7, 1, 3);
        vm.prank(a[0]);
        g.publish{value: 7 * U}(CP, council, sigs);
        require(g.currentLimit() == 40 && g.oldFree() == 20);
    }

    function advance() internal {
        propose();
        vm.roll(block.number + 1);
        g.review(council, signatures("review@8", 7, 0, 6));
        require(g.tick() == 8 && g.currentLimit() == 40);
    }

    function testConflictAndDuplicateApproval() public {
        advance();
        bytes[] memory s = signatures("admit/plan-only/until9/own-recovery", 7, 5, 4);
        vm.expectRevert();
        vm.prank(a[7]);
        g.admit(a[7], council, s);
        vm.expectRevert();
        vm.prank(a[5]);
        g.admit(a[5], [uint8(7), 7], s);
        s[0] = s[3];
        vm.expectRevert();
        vm.prank(a[5]);
        g.admit(a[5], council, s);
        require(g.team(5) == address(0));
    }

    function testBuyerVetoPreservesClaims() public {
        advance();
        bytes[] memory s = signatures("admit/plan-only/until9/own-recovery", 7, 5, 4);
        vm.prank(a[0]);
        g.object();
        vm.expectRevert();
        vm.prank(a[5]);
        g.admit(a[5], council, s);
        vm.prank(a[0]);
        g.exit(d);
        g.withdraw(d, 3);
        g.settleFee(d);
        require(a[0].balance == 700 * U && a[3].balance == 180 * U && a[1].balance == 7 * U);
        require(g.pendingWei() == 0 && g.openClaims() == 0 && address(g).balance == 0);
    }

    function testGovernance(bool feeFirst) public {
        advance();
        bytes[] memory s = signatures("admit/plan-only/until9/own-recovery", 7, 5, 4);
        vm.prank(a[5]);
        g.admit(a[5], council, s);

        bytes[] memory old = signatures("rotate", 7, 5, 4);
        g.rotate(7, 5, council, old);
        vm.prank(a[1]);
        g.observeFee(d);
        if (feeFirst) g.settleFee(d);
        require(g.generation() == 8 && g.operator() == a[5]);

        bytes[] memory fresh = signatures("enact32@9", 8, 0, 3);
        vm.expectRevert();
        g.enact(council, fresh);
        vm.roll(g.publicationBlock() + 4);
        g.enact(council, fresh);
        require(g.available() == (feeFirst ? 16 : 12));
        if (!feeFirst) g.settleFee(d);
        g.settleFee(d);
        require(a[1].balance == 7 * U && g.oldFree() == 24 && address(g).balance == 880 * U);
        require(g.available() == 16);
        require(g.tick() == 9 && g.currentLimit() == 32 && g.oldFree() == 24);
        g.rotate(8, 6, council, signatures("rotate", 8, 6, 4));
        g.rotate(7, 5, council, old);
        require(g.generation() == 9 && g.operator() == a[6]);
        vm.prank(a[5]);
        g.grant(8, 1, "");
        vm.prank(a[6]);
        g.grant(9, 17, "");
        require(g.authorized() == 0);
        bytes32 h = keccak256(abi.encode(d, "planning-mandate", uint8(9), CP, a[6], uint8(16)));
        bytes memory consent = approval(0, h);
        vm.prank(a[6]);
        g.grant(9, 16, consent);
        require(g.authorized() == 16 && g.available() == 0);
        vm.prank(a[0]);
        g.exit(d);
        g.withdraw(d, 3);
        vm.prank(a[0]);
        g.exit(d);
        require(g.authorized() == 0 && a[0].balance == 700 * U && a[3].balance == 180 * U && a[2].balance == 120 * U);
        require(g.pendingWei() == 0 && g.openClaims() == 0 && address(g).balance == 0);
    }
}
