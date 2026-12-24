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


	using EAI for EAI.Timeout;
	using EAI for EAI.MaxNumberOfOperation;
	using EAI for EAI.MaxNumberOfOperationByTime;
	using EAI for EAI.MessageContent_Number;
	using EAI for EAI.MessageContent_Number_PerTime;

	string numberOfAddresses;
	string weight;
	string productValue;
	uint32 soma;
	EAI.Timeout timeLimit;

	//---------------- Vectors of terms related to the requestDelivery clause(_C1). ----------------
	EAI.MaxNumberOfOperation[] maxNumberOfOperation_C1;
	EAI.MaxNumberOfOperationByTime[] maxNumberOfOperationByTime_C1;
	EAI.MessageContent_Number[] messageContent_Number_C1;
	EAI.MessageContent_Number_PerTime[] messageContent_Number_PerTime_C1;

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
		productValue = "//body/product/value/text()";
		soma = 4+5;
		timeLimit = EAI.createTimeout( 20 );	
		
		//---------------- Terms related to the requestDelivery clause (C1). ----------------
		maxNumberOfOperation_C1.push(EAI.createMaxNumberOfOperation( 4 ));
		maxNumberOfOperation_C1.push(EAI.createMaxNumberOfOperation( 3 ));
		maxNumberOfOperationByTime_C1.push(EAI.createMaxNumberOfOperationByTime( 2, uint8(EAI.TimeUnit.MINUTE) ));
		messageContent_Number_C1.push(EAI.createMessageContent_Number( numberOfAddresses, "==", 1 ));
		messageContent_Number_PerTime_C1.push(EAI.createMessageContent_Number_PerTime( weight, "==", 100, uint8(EAI.TimeUnit.MINUTE) ));
		messageContent_Number_C1.push(EAI.createMessageContent_Number( productValue, "<", 20000 ));
	}
	
	function right_requestDelivery(
		uint32 accessDateTime,
		uint256[] memory messageContent_Number,
		uint256[] memory messageContent_Number_PerTime
		) public onlyProcess() withinValidity() returns(bool){
		if(
			maxNumberOfOperation_C1[0].hasAvailableOperations() &&
			maxNumberOfOperation_C1[1].hasAvailableOperations() &&
			maxNumberOfOperationByTime_C1[0].hasAvailableOperations_ByTime(accessDateTime) &&
			messageContent_Number_C1[0].evaluateNumberContent(messageContent_Number[0]) &&
			messageContent_Number_PerTime_C1[0].evaluateNumberPerTime(accessDateTime,messageContent_Number_PerTime[0]) &&
			messageContent_Number_C1[1].evaluateNumberContent(messageContent_Number[1])
			){
			maxNumberOfOperation_C1[0].decreaseOneOperation();
			maxNumberOfOperation_C1[1].decreaseOneOperation();
			maxNumberOfOperationByTime_C1[0].decreaseOneOperation_ByTime(accessDateTime);
			messageContent_Number_PerTime_C1[0].decreaseTheLastContentOfRestingAmount();						
			return true;
		}else{	
			emit failEvent("Request operation did not meet all requirements");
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
