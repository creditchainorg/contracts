// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

function until() view returns (uint64) {
    return uint64(block.timestamp + 60);
}

import {Continuity} from "../src/Continuity.sol";

interface Controls {
    function deal(address who, uint256 n) external;
    function prank(address caller) external;
    function warp(uint256 timestamp) external;
    function expectRevert() external;
    function addr(uint256 i) external returns (address);
    function sign(uint256 i, bytes32 h) external returns (uint8, bytes32, bytes32);
    function etch(address to, bytes calldata code) external;
}

contract Rejector {
    receive() external payable {
        revert();
    }
}

contract RecoveryTest {
    Controls constant vm = Controls(address(uint160(uint256(keccak256("hevm cheat code")))));
    address[10] team;
    bytes32 domain;
    Continuity resource;
    uint256 constant UNIT = 1e12;

    function setUp() external {
        for (uint256 i; i < 10; ++i) {
            team[i] = vm.addr(100 + i);
        }
        resource = make();
        domain = resource.domain();
        vm.deal(team[0], 2000 * UNIT);
    }

    function make() internal returns (Continuity) {
        return new Continuity(
            keccak256("local network"), keccak256("new licensed plan"), uint64(block.timestamp + 900), team, false
        );
    }

    function signatures() internal returns (bytes[4] memory proof) {
        for (uint256 i; i < 4; ++i) {
            (uint8 v, bytes32 r, bytes32 s) = vm.sign(
                100 + i,
                keccak256(
                    abi.encodePacked(
                        "\x19Ethereum Signed Message:\n32", resource.admission(bytes32(uint256(71)), until())
                    )
                )
            );
            proof[i] = abi.encodePacked(r, s, v);
        }
    }

    function reject(Continuity c, bytes[4] memory p) internal {
        bytes32 d = c.domain();
        vm.prank(team[0]);
        vm.expectRevert();
        c.fund{value: 1000 * UNIT}(d, bytes32(uint256(71)), until(), p);
        require(address(c).balance == 0 && c.pendingWei() == 0 && c.openClaims() == 0 && !c.funded());
    }

    function testRecoveryRequiredPerParty() public {
        for (uint256 i; i < 4; ++i) {
            bytes[4] memory p = signatures();
            p[i] = "";
            reject(resource, p);
        }
    }

    function testNewDomainAndDeadlineRefuseReplay() public {
        bytes[4] memory p = signatures();
        reject(make(), p);
        vm.warp(resource.deadline());
        reject(resource, p);
    }

    function testRejectingBeneficiaryRetainsClaimAndDoesNotVetoExit() public {
        bytes[4] memory p = signatures();
        vm.prank(team[0]);
        resource.fund{value: 1000 * UNIT}(domain, bytes32(uint256(71)), until(), p);
        vm.prank(team[0]);
        resource.vest(domain);
        resource.withdraw(domain, 2);
        vm.etch(team[3], type(Rejector).runtimeCode);
        vm.expectRevert();
        resource.withdraw(domain, 3);
        require(resource.pendingWei() == 880 * UNIT && resource.openClaims() == 2 && team[3].balance == 0);
        vm.warp(resource.deadline());
        resource.exit(domain);
        require(resource.pendingWei() == 180 * UNIT && team[0].balance == 1700 * UNIT);
        vm.etch(team[3], "");
        resource.withdraw(domain, 3);
        resource.withdraw(domain, 3);
        require(team[3].balance == 180 * UNIT && resource.pendingWei() == 0 && resource.openClaims() == 0);
    }

    function testOneUseAndBoundWitness() public {
        bytes[4] memory p = signatures();
        uint64 t = until();
        vm.prank(team[0]);
        vm.expectRevert();
        resource.fund{value: 1000 * UNIT}(domain, bytes32(uint256(72)), t, p);
        vm.prank(team[0]);
        vm.expectRevert();
        resource.fund{value: 1000 * UNIT}(domain, bytes32(uint256(71)), t + 1, p);
        vm.prank(team[0]);
        resource.fund{value: 1000 * UNIT}(domain, bytes32(uint256(71)), t, p);
        vm.prank(team[0]);
        vm.expectRevert();
        resource.fund{value: 1000 * UNIT}(domain, bytes32(uint256(71)), t, p);
        vm.prank(team[3]);
        vm.expectRevert();
        resource.revoke();
        require(resource.pendingWei() == 1000 * UNIT && resource.openClaims() == 1);
    }

    function testExpiredWitness() public {
        bytes[4] memory p = signatures();
        uint64 t = until();
        vm.warp(t);
        vm.prank(team[0]);
        vm.expectRevert();
        resource.fund{value: 1000 * UNIT}(domain, bytes32(uint256(71)), t, p);
        require(!resource.funded());
    }

    function testEachParticipantMayRevoke() public {
        for (uint256 i; i < 4; ++i) {
            resource = make();
            bytes[4] memory p = signatures();
            vm.prank(team[4]);
            vm.expectRevert();
            resource.revoke();
            vm.prank(team[i]);
            resource.revoke();
            reject(resource, p);
        }
    }

    function testLiveInboxRollback() public {
        resource = new Continuity(keccak256("lab"), keccak256("reject"), uint64(block.timestamp + 900), team, true);
        domain = resource.domain();
        bytes[4] memory p = signatures();
        vm.prank(team[0]);
        resource.fund{value: 1000 * UNIT}(domain, bytes32(uint256(71)), until(), p);
        vm.prank(team[0]);
        resource.vest(domain);
        resource.withdraw(domain, 2);
        vm.warp(resource.deadline());
        resource.exit(domain);
        vm.expectRevert();
        resource.withdraw(domain, 3);
        require(resource.pendingWei() == 180 * UNIT && resource.openClaims() == 1 && !resource.collected(3));
        vm.prank(team[4]);
        vm.expectRevert();
        resource.enable(domain);
        vm.prank(team[3]);
        resource.enable(domain);
        vm.prank(team[3]);
        vm.expectRevert();
        resource.enable(domain);
        resource.withdraw(domain, 3);
        resource.withdraw(domain, 3);
        require(team[3].balance == 180 * UNIT && resource.pendingWei() == 0 && resource.openClaims() == 0);
    }
}
