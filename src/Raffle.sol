// SPDX-License-Identifier: MIT

/* Solidity File Layout (recommended)
  pragma solidity ...
  import "..." (external dependencies)
  errors (custom errors)
  interfaces, libraries

  contract MyContract {
    Type declarations (enums, structs)
    State variables (constants, immutables, then others; visibility ordered)
    Events
    Modifiers

    [Functions]
      Constructor
      receive() / fallback()
      External functions
      Public functions
      Internal functions
      Private functions
      View / Pure helper getters
  }
*/

pragma solidity 0.8.19;

import {VRFConsumerBaseV2Plus} from "lib/chainlink-brownie-contracts/contracts/src/v0.8/vrf/dev/VRFConsumerBaseV2Plus.sol";
import {VRFV2PlusClient} from "lib/chainlink-brownie-contracts/contracts/src/v0.8/vrf/dev/libraries/VRFV2PlusClient.sol";

//Interfaces & Libraries

/**
 * @title A Sample Raffle Contract
 * @author Odejide Oluwafemi
 * @notice This contract is for creating a simple Raffle System
 * @dev Implements Chainlink VRFv2.5
 */

contract Raffle is VRFConsumerBaseV2Plus {
    // Errors
    error Raffle__SendMoreToEnterRaffle();
    error Raffle__TransferFailed();
    error Raffle__NotOpen();
    error Raffle__UpkeepNotNeeded(uint256 balance, uint256 playersLength, uint256 raffleState);

    // Type declarations (enums, structs)
    enum RaffleState {
        OPEN,
        CALCULATING
    }

    // State variables (constants, immutables, then others; visibility ordered)
    uint256 private immutable I_ENTRANCE_FEE;
    RaffleState private sRaffleState;
    /**
     * @dev The Duration of the lottery in seconds
     */
    
    uint256 private immutable I_INTERVAL;
    address payable[] private sPlayers;
    uint256 private sLastTimeStamp;
    address private sRecentWinner;

    /**
     * @dev VRF Variables
     */
    uint16 private constant REQUEST_CONFIRMATIONS = 3;
    uint32 private constant NUM_WORDS = 1;
    uint32 private immutable I_CALLBACK_GAS_LIMIT;
    bytes32 private immutable I_KEY_HASH;
    uint256 private immutable I_SUBSCRIPTION_ID;

    // Events
    event RaffleEntered(address indexed player);
    event WinnerPicked(address indexed winner);
    event RequestedRaffleWinner(uint256 indexed requestId);

    constructor(
        uint256 entranceFee,
        uint256 interval,
        address vrfCoordinator,
        bytes32 gasLane,
        uint256 subscriptionId,
        uint32 callbackGasLimit
    ) VRFConsumerBaseV2Plus(vrfCoordinator) {
        I_ENTRANCE_FEE = entranceFee;
        I_INTERVAL = interval;
        sLastTimeStamp = block.timestamp;
        sRaffleState = RaffleState.OPEN;

        I_KEY_HASH = gasLane;
        I_SUBSCRIPTION_ID = subscriptionId;
        I_CALLBACK_GAS_LIMIT = callbackGasLimit;
    }

    function enterRaffle() external payable {
      if (sRaffleState != RaffleState.OPEN) revert Raffle__NotOpen();
      if (msg.value < I_ENTRANCE_FEE) revert Raffle__SendMoreToEnterRaffle();
      sPlayers.push(payable(msg.sender));
      emit RaffleEntered(msg.sender);
    }

    // When should the winner be picked?
    /**
      * @dev This is the function that the CHaillink nodes will call to see if the lottery is
      * ready to have a winner picked.
      * The following should be true in order for upkeepNeeded to be true:
      * 1. The time interval has passed between raffle runs.
      * 2. The lottery is in an "OPEN" state.
      * 3. The contract has ETH.
      * 4. Implicitly, your subscription is funded with LINK.
      * @param - ignored
      * @return upkeepNeeded - true if the lottery should pick a winner, false otherwise.
      * @return - empty bytes object, we don't use this in our implementation.
    */
    function checkUpkeep (bytes memory /* checkData */)
      public
      view
      returns (bool upkeepNeeded, bytes memory /* performData */)
    {
      bool timeHasPassed = ((block.timestamp - sLastTimeStamp) < I_INTERVAL);
      bool isOpen = (sRaffleState == RaffleState.OPEN);
      bool hasBalance = address(this).balance > 0;
      bool hasPlayers = sPlayers.length > 0;
      upkeepNeeded = (timeHasPassed && isOpen && hasBalance && hasPlayers);
      return (upkeepNeeded, bytes(""));
    } 

    function performUpkeep(bytes calldata /* performData */) external {
        (bool upkeepNeeded, ) = checkUpkeep("");
        if (!upkeepNeeded) revert Raffle__UpkeepNotNeeded(address(this).balance, sPlayers.length, uint256(sRaffleState));

        sRaffleState = RaffleState.CALCULATING;

        VRFV2PlusClient.RandomWordsRequest memory request = VRFV2PlusClient.RandomWordsRequest({
              keyHash: I_KEY_HASH,
              subId: I_SUBSCRIPTION_ID,
              requestConfirmations: REQUEST_CONFIRMATIONS,
              callbackGasLimit: I_CALLBACK_GAS_LIMIT,
              numWords: NUM_WORDS,
              extraArgs: VRFV2PlusClient._argsToBytes(
                // Set nativePayment to true to pay for VRF requests with Sepolia ETH instead of LINK
                VRFV2PlusClient.ExtraArgsV1({nativePayment: false})
              )
          });

        
        uint256 requestId = s_vrfCoordinator.requestRandomWords(request);
        emit RequestedRaffleWinner(requestId);
    }

    function fulfillRandomWords(
        uint256 /* requestId */,
        uint256[] calldata randomWords
    ) internal override {
      // Checks (requires, conditionals)

      // Effects
      uint256 winnerIndex = randomWords[0] % sPlayers.length;
      address payable recentWinner = sPlayers[winnerIndex];
      sRecentWinner = recentWinner;
      emit WinnerPicked(recentWinner);
      // Reset
      sPlayers = new address payable[](0);
      sLastTimeStamp = block.timestamp;
      sRaffleState = RaffleState.OPEN;

      // Interactions
      (bool success, ) = recentWinner.call{value: address(this).balance}("");
      if(!success)  revert Raffle__TransferFailed();
    }

    /* Getter Functions  */
     function getRaffleState() public view returns (RaffleState) {
        return sRaffleState;
    }

    function getNumWords() public pure returns (uint256) {
        return NUM_WORDS;
    }

    function getRequestConfirmations() public pure returns (uint256) {
        return REQUEST_CONFIRMATIONS;
    }

    function getRecentWinner() public view returns (address) {
        return sRecentWinner;
    }

    function getPlayer(uint256 index) public view returns (address) {
        return sPlayers[index];
    }

    function getLastTimeStamp() public view returns (uint256) {
        return sLastTimeStamp;
    }

    function getInterval() public view returns (uint256) {
        return I_INTERVAL;
    }

    function getEntranceFee() public view returns (uint256) {
        return I_ENTRANCE_FEE;
    }

    function getNumberOfPlayers() public view returns (uint256) {
        return sPlayers.length;
    }
}
