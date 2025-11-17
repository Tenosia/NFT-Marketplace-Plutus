# Martify - NFT Marketplace Smart Contract

A production-ready NFT marketplace smart contract for the Cardano blockchain, powered by Plutus. This contract enables secure, decentralized trading of NFTs with built-in marketplace fees and royalty support.

## Overview

Martify is a simple yet powerful contract that allows NFT owners to list their tokens for sale. When an NFT is listed, it's locked in a smart contract with sale parameters. Buyers can then purchase the NFT by submitting a transaction that meets all the validator requirements, including payment of the sale price, marketplace fees, and optional royalties.

### Key Features

- **Secure NFT Trading**: NFTs are locked in a smart contract until purchase or cancellation
- **Marketplace Fees**: Configurable fees (2% for single purchases, 1% for bulk)
- **Royalty Support**: Built-in support for creator royalties
- **Price Updates**: Sellers can update listing prices without canceling
- **Bulk Purchases**: Support for buying multiple NFTs in a single transaction
- **Optimized Code**: Refactored for maintainability and performance

## Project Structure

```
martify.contracts/
├── src/
│   ├── Market/
│   │   ├── Types.hs          # Core data types and schemas
│   │   ├── Onchain.hs        # On-chain validator logic
│   │   ├── Offchain.hs       # Off-chain contract endpoints
│   │   ├── Trace.hs          # Emulator testing scenarios
│   │   └── Constants.hs      # Configuration constants
│   ├── Utility.hs            # Utility functions and market parameters
│   └── SerialiseJSON.hs      # JSON serialization utilities
├── app/
│   ├── market-plutus.hs      # Script compilation tool
│   └── datum-json.hs         # Datum JSON generator
├── martify.cabal             # Cabal build configuration
└── cabal.project            # Project dependencies
```

## Installation & Setup

### Prerequisites

- GHC 8.10.x or compatible
- Cabal 3.0 or later
- Access to Plutus dependencies (via cabal.project)

### Building the Project

```bash
# Clone the repository
git clone <repository-url>
cd martify.contracts

# Build the project
cabal build

# Enter the REPL
cabal repl
```

## Usage

### Testing in Emulator

1. Start the REPL:
   ```bash
   cabal repl
   ```

2. Load the trace module:
   ```haskell
   :l src/Market/Trace.hs
   ```

3. Run the test:
   ```haskell
   test
   ```

4. To modify the test scenario, edit `src/Market/Trace.hs`

### Contract Endpoints

The contract provides the following endpoints:

- **`start`**: List an NFT for sale
  - Parameters: `StartParams` (price, currency symbol, token name)
  - Seller's address is automatically determined from the wallet

- **`buy`**: Purchase a single NFT
  - Parameters: `BuyParams` (currency symbol, token name)
  - Automatically reads price and seller from the datum

- **`buy'`**: Purchase multiple NFTs in bulk (reduced fee: 1%)
  - Parameters: `(BuyParams, BuyParams)` - two tokens to purchase
  - Both NFTs must be available for sale

- **`close`**: Cancel a sale and retrieve the NFT
  - Parameters: `BuyParams` (currency symbol, token name)
  - Only the seller can close their own sale

- **`updateContract`**: Update the validator hash (advanced)

- **`sendToken`**: Send tokens (for testing)

### Fee Structure

- **Single Purchase**: 2% marketplace fee
- **Bulk Purchase**: 1% marketplace fee (when buying 2+ NFTs)
- **Royalties**: Configurable per NFT (0-100%, in basis points)

### Payment Distribution

When an NFT is purchased:
1. **Buyer** receives the NFT
2. **Seller** receives: `price - marketplace_fee - royalty`
3. **Marketplace** receives: `marketplace_fee` (1-2% depending on purchase type)
4. **Royalty Recipient** receives: `royalty` (if configured)

## Contract Architecture

### On-Chain Validator (`Market.Onchain`)

The validator enforces:
- Correct payment amounts (price, fees, royalties)
- NFT is transferred to buyer
- Only seller can close their own sale
- Single NFT per transaction (prevents double-spending)

### Off-Chain Contract (`Market.Offchain`)

Handles:
- Transaction construction
- UTXO management
- Error handling and logging
- Fee calculations

### Constants (`Market.Constants`)

Centralized configuration:
- `marketFeePercent`: 2% (0.02) for single purchases
- `marketFeePercentBulk`: 1% (0.01) for bulk purchases
- `minAdaOutput`: 1.7241 ADA minimum UTXO requirement
- `feeBasisPoints`: 10 (1% in basis points)
- `royaltyBasisPoints`: 1000 (100% in basis points)

## Code Optimizations

### Recent Improvements

1. **Extracted Magic Numbers**: All hardcoded values moved to `Market.Constants`
2. **Refactored Calculations**: Centralized fee and payment calculation functions
3. **Improved Error Messages**: More descriptive error messages with token information
4. **Type Safety**: Better handling of edge cases and validation
5. **Documentation**: Comprehensive comments and module documentation
6. **Security**: Enhanced validator checks and error handling

### Key Functions

- `calculateSellerPayment`: Computes seller payment after fees and royalties
- `calculateMarketFee`: Calculates marketplace fee
- `calculateRoyalty`: Computes royalty payment
- `findSale`: Locates a sale by currency symbol and token name

## Compiling the Script

To compile the Plutus script for deployment:

```bash
cabal run market-plutus [script-number] [output-filename]
```

Example:
```bash
cabal run market-plutus 42 market_mainnet_final.plutus
```

## Generating Datum JSON

To generate JSON for datums (required for CLI transactions):

```bash
cabal run datum-json <price> <seller> <token-name> <currency-symbol> <royalty-address> <royalty-percentage>
```

Example:
```bash
cabal run datum-json 100000000 "4b4355acf5e549d4cd26408723d1c8d87a98db7598e40bb1cd3b343e" "MyNFT" "66" "4b4355acf5e549d4cd26408723d1c8d87a98db7598e40bb1cd3b343e" 0
```

**Note**: The seller and royalty addresses must be in Base16 format (not Bech32). You can find the Base16 format on Cardanoscan.io.

## Production Deployment

### Mainnet Parameters

The contract uses `mpMainnet` from `Utility.hs` for mainnet deployment. Ensure the fee address is correctly configured:

```haskell
companyPkhMainnet :: PubKeyHash
companyPkhMainnet = "09aaedfc2c267948a623a4dddd093327c235c3fa88a47f14d41a7347"

mpMainnet :: MarketParams
mpMainnet = MarketParams companyPkhMainnet
```

### Testnet Parameters

For testnet, use `mpReal` from `Utility.hs`.

## Security Considerations

1. **Validator Checks**: The on-chain validator strictly enforces:
   - Correct payment amounts
   - NFT transfer to buyer
   - Seller authorization for closing
   - Single NFT per transaction

2. **Fee Verification**: All fees are verified on-chain to prevent manipulation

3. **Royalty Validation**: Royalties are only paid if the percentage is non-zero

4. **Input Validation**: Price updates require positive values

## Known Limitations

- Maximum of 2 NFTs per bulk purchase (can be extended)
- Royalty percentage is stored as an integer (0-100)
- Minimum ADA requirement for UTXO outputs (Cardano protocol requirement)

## Contributing

Contributions are welcome! Please ensure:
- Code follows the existing style
- All tests pass
- Documentation is updated
- Security implications are considered

## License

Apache-2.0 License - see LICENSE file for details

## Authors

- Alain Magazin (alain.magazin@outlook.com)
- Abdelkrim Dib

## Donations

We appreciate financial support to help us continue improving this project.

**ADA Address**: `addr1vycmju7zumcgq5wsdmdwkxafhhuu3xeed60auwngww2fkjcr38qjm`

## Live Marketplaces

The Martify contract is currently used by several production marketplaces on Cardano:

- [jpg.store](https://jpg.store)
- [martify.io](https://martify.io)
- [Filthy Rich Horses Marketplace](https://filthyrichhorses.com/marketplace)

## Support

For issues, questions, or contributions, please open an issue on the repository.

---

**Version**: 0.1.0.0  
**Last Updated**: 2024  
**Plutus Version**: Compatible with Plutus v1.0.14
