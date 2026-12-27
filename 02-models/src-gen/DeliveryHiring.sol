//SPDX-License-Identifier: MIT
pragma solidity ^0.8.10;
import "./libs/EAI.sol";

contract DeliveryHiring {

	bool activated;
	uint32 beginDate; 
	uint32 dueDate; 	
	using EAI for EAI.Party;

	EAI.Party application;
	EAI.Party process;
	mapping(address=>EAI.Party) mapParty;

	event failEvent(string _logMessage);
	event successEvent(string _logMessage);

enum RequestState { None, Pending, Fulfilled, Violated, Expired }
struct RequestRecord {
    RequestState state;
    uint32 requestedAt;
    uint256 responseClauseId;
    address responder;
    EAI.Timeout[] timeouts;
    uint32[] quotaWindowEnds;
}
mapping(uint256 => RequestRecord) private requests;
event RequestOpened(uint256 indexed requestId, uint256 indexed responseClauseId, uint32 requestedAt, address responder);
event RequestClosed(uint256 indexed requestId, RequestState state);

	using EAI for EAI.MaxNumberOfOperationByTime;
	using EAI for EAI.MessageContent_Number;
	using EAI for EAI.Timeout;

	string numberOfAddresses;
	string weight;

	//---------------- Vectors of terms related to the requestDelivery clause(_C1). ----------------
	EAI.MaxNumberOfOperationByTime[] maxNumberOfOperationByTime_C1;
	EAI.MessageContent_Number[] messageContent_Number_C1;

	//---------------- Vectors of terms related to the responseOrder clause(_C2). ----------------
	EAI.Timeout[] timeout_C2;
	EAI.MessageContent_Number[] messageContent_Number_C2;

	constructor(address _applicationWallet){
		activated = true;		
		beginDate = 1767265200;
		dueDate = 1798750800;
		application = EAI.createParty("deliverySystem", _applicationWallet, false);             
		process = EAI.createParty("integrationProcess", msg.sender, true);    
		mapParty[msg.sender] = process;
		mapParty[_applicationWallet] = application;
		
		// Create and assign the values to variables related to the variables from jabuti and the terms of the clauses
		numberOfAddresses = "count(//body/perosonalInformation/address/cep)";
		weight = "//body/package/weight/text()";
		
		//---------------- Terms related to the requestDelivery clause (C1). ----------------
		maxNumberOfOperationByTime_C1.push(EAI.createMaxNumberOfOperationByTime( 3, uint8(EAI.TimeUnit.MINUTE) ));
		messageContent_Number_C1.push(EAI.createMessageContent_Number( numberOfAddresses, "==", 1 ));
		messageContent_Number_C1.push(EAI.createMessageContent_Number( weight, "<=", 100 ));
		
		//---------------- Terms related to the responseOrder clause (C2). ----------------
		timeout_C2.push(EAI.createTimeout( 20 ));
		messageContent_Number_C2.push(EAI.createMessageContent_Number(  "//budget/deliveryTime/text()", "<=", 15 ));
	}
	
	function right_requestDelivery(
		uint256 requestId,
		uint32 accessDateTime,
		uint256[] memory messageContent_Number
		) public onlyProcess() withinValidity() returns(bool){
require(requestId != 0, "Request ID must be nonzero");
RequestRecord storage requestRecord = requests[requestId];
require(requestRecord.state == RequestState.None, "Request ID already used");
		if(
			maxNumberOfOperationByTime_C1[0].hasAvailableOperations_ByTime(accessDateTime) &&
			messageContent_Number_C1[0].evaluateNumberContent(messageContent_Number[0]) &&
			messageContent_Number_C1[1].evaluateNumberContent(messageContent_Number[1])
			){
	requestRecord.state = RequestState.Pending;
	requestRecord.requestedAt = accessDateTime;
	requestRecord.responseClauseId = 2;
	requestRecord.responder = application.walletAddress;
	for (uint256 i = 0; i < timeout_C2.length; i++) {
	    requestRecord.timeouts.push(EAI.createTimeout(timeout_C2[i].timeIncrement));
	    requestRecord.timeouts[i].setEndTimeInTimeout(accessDateTime);
	}
	emit RequestOpened(requestId, 2, accessDateTime, requestRecord.responder);
			consumeRequestQuota(requestRecord, 0, accessDateTime);
			return true;
		}else{	
			emit failEvent("Request operation did not meet all requirements");
			return false;
		}
	
	}
 		
	function obligation_responseOrder(
		uint256 requestId,
		uint32 accessDateTime,
		uint256[] memory messageContent_Number
		) public onlyApplication() withinValidity() returns(bool){
		require(mapParty[msg.sender].isAware(), "The Application party should sign the contract before interact with it.");	   	 
RequestRecord storage requestRecord = requests[requestId];
require(requestRecord.state == RequestState.Pending, "Request is not pending");
require(requestRecord.responseClauseId == 2, "Incorrect response clause");
require(requestRecord.responder == msg.sender, "Incorrect responder");
require(accessDateTime >= requestRecord.requestedAt, "Response predates request");
		if(
			!requestRecord.timeouts[0].isTimeoutEnded(accessDateTime) &&
			messageContent_Number_C2[0].evaluateNumberContent(messageContent_Number[0])
			){
	requestRecord.state = RequestState.Fulfilled;
	emit RequestClosed(requestId, RequestState.Fulfilled);
			return true;
		}else{	
	requestRecord.state = hasExpiredTimeout(requestRecord, accessDateTime) ? RequestState.Expired : RequestState.Violated;
	if (requestRecord.state == RequestState.Expired) {
	    restoreRequestQuota(requestRecord, accessDateTime);
	}
	emit RequestClosed(requestId, requestRecord.state);
			emit failEvent("response performed outside of time limit or delivery time too long");
			return false;
		}
	
	}
// Contract validity uses the block timestamp; both boundaries are inclusive.
function isWithinValidity() public view returns (bool) {
    return block.timestamp >= beginDate && block.timestamp <= dueDate;
}
	
modifier withinValidity() {
    require(isWithinValidity(), "Outside contract validity period");
    _;
}
function getRequest(uint256 requestId) public view onlyInvolvedParties()
    returns (RequestState state, uint32 requestedAt, uint256 responseClauseId, address responder, uint256 timeoutCount) {
    RequestRecord storage record = requests[requestId];
    return (record.state, record.requestedAt, record.responseClauseId, record.responder, record.timeouts.length);
}

function getRequestDeadline(uint256 requestId, uint256 timeoutIndex) public view onlyInvolvedParties() returns (uint32) {
    require(requests[requestId].state != RequestState.None, "Unknown request");
    return requests[requestId].timeouts[timeoutIndex].endTime;
}

function hasExpiredTimeout(RequestRecord storage record, uint256 timestamp) private view returns (bool) {
    for (uint256 i = 0; i < record.timeouts.length; i++) {
        if (timestamp > record.timeouts[i].endTime) {
            return true;
        }
    }
    return false;
}

// Remember only the quota units actually consumed by this accepted request.
function consumeRequestQuota(RequestRecord storage record, uint256 quotaIndex, uint32 timestamp) private {
    EAI.MaxNumberOfOperationByTime storage quota = maxNumberOfOperationByTime_C1[quotaIndex];
    bool consumed = quota.decreaseOneOperation_ByTime(timestamp);
    record.quotaWindowEnds.push(consumed ? quota.endTime : 0);
}

function isOriginalQuotaWindow(RequestRecord storage record, EAI.MaxNumberOfOperationByTime storage quota,
    uint32 originalEnd, uint256 timestamp) private view returns (bool) {
    if (quota.endTime != originalEnd || timestamp < record.requestedAt) {
        return false;
    }
    if (quota.timeUnit <= uint8(EAI.TimeUnit.WEEK)) {
        return timestamp < originalEnd;
    }
    // Month endTime is a month number; include the year to avoid cross-year credits.
    (uint32 requestYear, uint32 requestMonth,) = EAI.timeStampToDate(record.requestedAt);
    (uint32 year, uint32 month,) = EAI.timeStampToDate(timestamp);
    return year == requestYear && (quota.timeUnit == uint8(EAI.TimeUnit.YEAR) || month == requestMonth);
}

// Called only while closing a Pending request as Expired; later closures are rejected.
function restoreRequestQuota(RequestRecord storage record, uint256 timestamp) private {
    for (uint256 i = 0; i < record.quotaWindowEnds.length; i++) {
        EAI.MaxNumberOfOperationByTime storage quota = maxNumberOfOperationByTime_C1[i];
        uint32 originalEnd = record.quotaWindowEnds[i];
        if (originalEnd != 0 && isOriginalQuotaWindow(record, quota, originalEnd, timestamp)
            && quota.rest < quota.amount) {
            quota.increaseOneOperation_ByTime();
        }
    }
}

// A monitor must submit through the process or application wallet; no separate role is added.
// It remains callable after dueDate to record unresolved obligations.
function expireRequest(uint256 requestId) public onlyInvolvedParties() returns (bool) {
    RequestRecord storage record = requests[requestId];
    require(record.state == RequestState.Pending, "Request is not pending");
    require(hasExpiredTimeout(record, block.timestamp), "Response deadline has not elapsed");
    record.state = RequestState.Expired;
    restoreRequestQuota(record, block.timestamp);
    emit failEvent("Response not received within time limit");
    emit RequestClosed(requestId, RequestState.Expired);
    return true;
}
	/* the process sign the contract by default, the function signContract 
    is used to get the applicationParty signature*/      
    function signContract() public onlyApplication() returns(bool) {
        require(application.aware == false, "The contract is already signed");        
        application.aware = true;  
        updateMapParty(msg.sender, application);
		return true;
    }
 
    function updateMapParty(address _walletAddress, EAI.Party storage _party)internal returns(bool){       
        mapParty[_walletAddress] = _party;
		return true;
    }
    
    /* It only possible to change the name and the address of the party. 
    After change the  party, the new party need to sign the contract */
    function changeApplicationParty(string memory _name, address _walletAddress) public returns(bool) {       
        require(process.walletAddress == msg.sender, "Only the process can execute this operation");
        delete mapParty[application.walletAddress];
        application = EAI.createParty(_name, _walletAddress, false);          
        updateMapParty(_walletAddress, application);
        return true;       
    }
    
    function getProcessAddress() public view onlyInvolvedParties returns(address){
        return process.walletAddress;
    }
    
    function getApplicationAddress() public view onlyInvolvedParties returns(address){
        return application.walletAddress;
    }
 
    function getParty(address _walletAddress) public view onlyInvolvedParties returns(EAI.Party memory){
        return mapParty[_walletAddress];
    }
    
    modifier onlyApplication(){        
        require(activated, "This contract is deactivated");            
        require(application.walletAddress == msg.sender, "Only the application can execute this operation");
        _;        
    }
 
    modifier onlyProcess(){
        require(activated, "This contract is deactivated");
        require(process.walletAddress == msg.sender, "Only the process can execute this operation");
        _;
    }
 
    modifier onlyInvolvedParties(){
        require(activated, "This contract is deactivated");
        require(
            (application.walletAddress == msg.sender || process.walletAddress == msg.sender ) ,
            "Only the process or the application can execute this operation");
        _;
    }
    
}
