// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

/// Single immutable mandate per deployment. Only the buyer attests to computation.
contract Market {
    uint public constant DEPOSIT=0.020 ether;
    uint public constant CAP=0.010 ether;
    uint public constant GAS=0.030 ether;
    address[6] public people; // buyer, B1, B2, C1, C2, keeper
    bytes32 public immutable job;
    uint public immutable duration;
    uint public end;
    uint public gross;
    uint public share;
    uint public seq;
    uint public state; // 0 open, 1 booked, 2 delegated, 3 emitted, 4 delivered, 5 settled, 6 refunded
    address public seller;
    address public helper;
    bytes32 public challenge;
    bytes32 public ledger;
    bytes32 public report;
    mapping(bytes32=>bool) public revoked;
    event Open(bytes32 indexed job,bytes32 instance,bytes32 rules);
    event Book(address indexed seller,uint gross,uint end,bytes32 signedBid);
    event Delegated(address indexed helper,address previous,uint amount,uint seq,bytes32 signedBid);
    event Revoked(bytes32 indexed quote);
    event Pulse(bytes32 signal);
    event Published(bytes32 challenge,bytes32 anchor,bytes32 salt,uint count);
    event Invoice(bytes32 indexed job,bytes32 indexed dataset,bytes32 line,uint amount);
    event Delivered(bytes32 ledger,bytes32 report);
    event Paid(address seller,address helper,uint sellerNet,uint share,uint returned,bytes32 acceptance);
    event Refunded(address buyer,uint amount);
    constructor(bytes32 instance,bytes32 rules,address[6] memory parties,uint interval) payable {
        require(msg.value==GAS*6+DEPOSIT && interval>=90 && interval<=1500,"gas");
        duration=interval;
        job=keccak256(abi.encode(block.chainid,address(this),instance,rules,parties,interval,uint(3)));
        people=parties;
        for(uint i;i<6;i++){
            require(parties[i]!=address(0) && parties[i].code.length==0,"key");
            for(uint j;j<i;j++)require(parties[i]!=parties[j],"duplicate role");
            pay(parties[i],GAS+(i==0?DEPOSIT:0));
        }
        emit Open(job,instance,rules);
    }
    function pay(address to,uint amount) private {
        (bool ok,)=payable(to).call{value:amount}("");
        require(ok,"transfer");
    }
    function ticket(address party,uint price,uint n,uint until) public view returns(bytes32){
        return keccak256(abi.encode(job,party,price,n,until));
    }
    function cancel(bytes32 bid) external {
        revoked[keccak256(abi.encode(msg.sender,bid))]=true;
        emit Revoked(bid);
    }
    function valid(address party,uint price,uint n,uint until,bytes calldata sig) private view returns(bytes32 t){
        t=ticket(party,price,n,until);
        require(!revoked[keccak256(abi.encode(party,t))],"revoked");
        require(until>block.timestamp && sig.length==65,"stale");
        bytes32 h=keccak256(abi.encodePacked("\x19Ethereum Signed Message:\n32",t));
        require(ecrecover(h,uint8(sig[64]),bytes32(sig[:32]),bytes32(sig[32:64]))==party,"signature");
    }
    function book(address b,uint price,uint until,bytes calldata sig) external payable {
        require(state==0 && msg.sender==people[0] && msg.value==DEPOSIT,"mandate");
        require((b==people[1] || b==people[2]) && price<=CAP && price>0,"provider");
        bytes32 t=valid(b,price,0,until,sig);
        end=block.timestamp+duration; gross=price; seller=b; state=1;
        emit Book(b,price,end,t);
    }
    modifier live(){require(block.timestamp<end && state>0 && state<5,"closed");_;}
    function pulse(bytes32 signal) external live {
        require(msg.sender==people[0] && state==1,"pulse"); emit Pulse(signal);
    }
    function delegate(address c,uint price,uint until,bytes calldata sig) external live {
        require((state==1 || state==2) && msg.sender==seller,"seller");
        require((c==people[3] || c==people[4]) && c!=helper && price>0 && price<=gross/2,"scope");
        bytes32 t=valid(c,price,++seq,until,sig);
        emit Delegated(c,helper,price,seq,t);
        helper=c;share=price;state=2;
    }
    function publish(bytes32 anchor,bytes32 salt,bytes32[] calldata lines,uint[] calldata amounts) external live {
        require(state==2 && msg.sender==people[0] && lines.length==amounts.length && lines.length>=2 && lines.length<=32,"dataset");
        challenge=keccak256(abi.encode(job,anchor,salt,seq,helper));
        state=3;
        emit Published(challenge,anchor,salt,lines.length);
        for(uint i;i<lines.length;i++){
            require(amounts[i]>0 && lines[i]!=0,"line");
            emit Invoice(job,challenge,lines[i],amounts[i]);
        }
    }
    function deliver(bytes32 l,bytes32 r) external live {
        require(state==3 && msg.sender==seller && l!=0 && r!=0,"delivery");
        state=4;ledger=l;report=r;
        emit Delivered(l,r);
    }
    function accept(bytes32 verdict) external live {
        require(state==4 && msg.sender==people[0] && verdict!=0,"buyer");
        state=5;
        pay(seller,gross-share);pay(helper,share);pay(people[0],DEPOSIT-gross);
        emit Paid(seller,helper,gross-share,share,DEPOSIT-gross,verdict);
    }
    function refund() external {
        require(block.timestamp>=end && state>0 && state<5,"refund");
        state=6;pay(people[0],DEPOSIT);emit Refunded(people[0],DEPOSIT);
    }
}
