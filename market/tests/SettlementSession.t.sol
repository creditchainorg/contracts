// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;
import {SettlementSession as Vault} from "../src/SettlementSession.sol";

interface SessionVm {
    function addr(uint256) external returns (address);
    function deal(address, uint256) external;
    function prank(address) external;
    function warp(uint256) external;
    function chainId(uint256) external;
    function expectRevert() external;
    function sign(uint256, bytes32) external returns (uint8, bytes32, bytes32);
}

contract TestRecipient {
    bool public blocked = true;
    function enable() external { blocked = false; }
    receive() external payable {
        require(!blocked);
        (bool ok,) = msg.sender.call(abi.encodeCall(Vault.withdraw, (payable(this))));
        require(!ok);
    }
}

contract SettlementSessionTest {
    SessionVm constant vm = SessionVm(address(uint160(uint256(keccak256("hevm cheat code")))));
    Vault internal vault;
    Vault.Policy internal p;
    Vault.Order[] internal terms;
    address payable constant seller = payable(address(10_001));
    address payable constant supplier = payable(address(10_002));
    uint256 constant KEY = 0x12345; // Disposable Foundry-only identity.
    bytes32 internal id;

    function setUp() public {
        vault = new Vault();
        p = Vault.Policy(vm.addr(KEY), bytes32(uint256(1)), keccak256("scope"), 12_000, 9_000, 5_000, uint64(block.timestamp + 600));
        vm.deal(p.buyer, 100_000);
        for (uint256 i = 1; i <= 2; ++i) {
            terms.push(Vault.Order(bytes32(i), keccak256(abi.encode(i)), seller, supplier,
                6_000, 4_500, 500, uint64(block.timestamp + 100 * i)));
        }
    }

    function fund() internal {
        vm.prank(p.buyer);
        id = vault.open{value:12_000}(p, terms);
    }
    function failOpen() internal {
        vm.expectRevert(); vm.prank(p.buyer); vault.open{value:12_000}(p, terms);
    }
    function sign(uint8 i) internal returns (Vault.Acceptance[] memory a) {
        a = new Vault.Acceptance[](1);
        bytes32 h = vault.voucher(id, i, terms[i].order, keccak256("work"));
        (uint8 v, bytes32 r, bytes32 s) = vm.sign(KEY, keccak256(abi.encodePacked("\x19Ethereum Signed Message:\n32",h)));
        a[0] = Vault.Acceptance(i, keccak256("work"), abi.encodePacked(r,s,v));
    }
    function testProviderAloneCloseBeforeWithdrawal() public {
        fund();
        Vault.Acceptance[] memory a = sign(0);
        vm.prank(seller); vault.redeem(p, terms, a);
        require(vault.credits(seller) == 4_000 && vault.totalClaims() == 4_500);
        vm.expectRevert(); vault.close(p, terms);
        vault.redeem(p, terms, sign(1));
        vault.close(p, terms);
        require(vault.outstanding()==0 && vault.totalClaims()==12_000);
        vault.withdraw(seller); vault.withdraw(supplier); vault.withdraw(payable(p.buyer));
        require(seller.balance==8_000 && supplier.balance==1_000 && p.buyer.balance==91_000);
        require(address(vault).balance==0 && vault.totalClaims()==0);
        vm.expectRevert(); vault.withdraw(seller);
        vm.expectRevert(); vault.close(p, terms);
        failOpen();
    }
    function testPerOrderTimeout() public {
        fund(); Vault.Acceptance[] memory late = sign(0);
        vm.warp(terms[0].expiry);
        vm.expectRevert(); vault.redeem(p, terms, late);
        vm.expectRevert(); vault.close(p, terms);
        Vault.Acceptance[] memory valid=sign(1);
        vm.warp(terms[1].expiry-1);
        vault.redeem(p,terms,valid); vault.close(p,terms);
        require(vault.credits(p.buyer)==7_500);
        vm.warp(p.end+50); vault.withdraw(seller);
        require(seller.balance==4_000);
    }
    function testUnacceptedWorkRefunded() public {
        fund(); vm.warp(p.end); vault.close(p,terms);
        require(vault.credits(seller)==0 && vault.credits(p.buyer)==12_000);
    }
    function testWrongKeyOrSignedData() public {
        fund(); Vault.Acceptance[] memory a=sign(0);
        a[0].index=1; vm.expectRevert();vault.redeem(p,terms,a);
        a[0].index=0;a[0].output=keccak256("other");vm.expectRevert(); vault.redeem(p,terms,a);
        a[0].signature=hex"1234";vm.expectRevert();vault.redeem(p,terms,a);
    }
    function testReusedVoucherAndOrder() public {
        fund(); Vault.Acceptance[] memory a=sign(0);
        vault.redeem(p,terms,a);
        vm.expectRevert(); vault.redeem(p,terms,a);
        p.mandate=bytes32(uint256(22));fund();
        vm.expectRevert(); vault.redeem(p,terms,a);
    }
    function testDifferentNetworkOrContract() public {
        fund();Vault.Acceptance[] memory a=sign(0);
        vault=new Vault();fund();
        vm.expectRevert(); vault.redeem(p,terms,a);
        a=sign(0);vm.chainId(block.chainid+1);failOpen();
        vm.expectRevert(); vault.redeem(p,terms,a);
    }
    function testNoPartialBatch() public {
        fund();Vault.Acceptance[] memory a=new Vault.Acceptance[](2);
        a[0]=sign(0)[0];a[1]=a[0];
        vm.expectRevert(); vault.redeem(p,terms,a);
        require(vault.outstanding()==12_000 && vault.totalClaims()==0);
    }
    function testNoRecipientSubstitution() public {
        fund();Vault.Acceptance[] memory a=sign(0);
        terms[0].supplier=address(0xddd);vm.expectRevert();vault.redeem(p,terms,a);
        vm.expectRevert();vault.withdraw(payable(address(0xddd)));
    }
    function testFundingBoundaries() public {
        p.principalCap--; failOpen(); p.principalCap++;
        p.grossCap--; failOpen(); p.grossCap++;
        p.maxPrice=4_499; failOpen();
        p.maxPrice=5_000; terms[1].order=terms[0].order;failOpen();
        terms[1].order=bytes32(uint256(3)); terms[1].expiry=p.end+1;failOpen();
        terms[1].expiry=p.end; terms[1].supplier=p.buyer;failOpen();
    }
    function testInvalidDepositorOrDuration() public {
        vm.deal(address(this),12_000); vm.expectRevert(); vault.open{value:12_000}(p,terms);
        vm.expectRevert(); vm.prank(p.buyer);vault.open{value:11_999}(p,terms);
        p.end=uint64(block.timestamp + 2 days);failOpen();
    }
    function testRejectingWalletCannotLockOthers() public {
        TestRecipient bad=new TestRecipient();
        terms[0].supplier=address(bad);fund();
        vault.redeem(p,terms,sign(0));
        vm.expectRevert();vault.withdraw(payable(bad));
        vault.withdraw(seller);
        require(vault.credits(address(bad))==500 && seller.balance==4_000);
        bad.enable();vault.withdraw(payable(bad));
        require(address(bad).balance==500);
    }
    function testFuzzCumulativeCap(uint32 cap) public {
        p.principalCap=cap%12_000;failOpen();
    }
}
