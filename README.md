# Iyup Smart Contracts

> Decentralized Real World Asset (RWA) tokenization platform with privacy-preserving document management on Sui blockchain

## Overview

Iyup is a comprehensive smart contract suite built on the Sui blockchain that enables secure tokenization of Real World Assets with privacy-preserving document management. The platform combines traditional RWA tokenization with cutting-edge zero-knowledge proofs and decentralized storage via Walrus.

## Key Features

- **🪙 RWA Tokenization**: Mint non-fungible tokens representing unique real-world assets
- **🏪 Decentralized Marketplace**: Trade RWA tokens with built-in escrow and fee mechanism
- **📄 Document Vault**: Immutable document storage with version history and audit trails
- **🔐 Zero-Knowledge Proofs**: Privacy-preserving document verification using Groth16 zk-SNARKs
- **🔑 Access Control**: Cryptographic commitment-based access management for encrypted documents
- **🐋 Walrus Integration**: Decentralized document storage using Walrus blob storage
- **✅ Auditor Endorsement**: Third-party verification system for legal compliance

## Architecture

### Module Structure

```
contracts/
├── sources/
│   ├── rwa_token.move           # NFT-like tokens for RWA
│   ├── marketplace.move         # Trading and escrow system
│   ├── vault.move               # Document registry with versioning
│   ├── zk_vault.move            # Zero-knowledge document vault
│   └── access_control.move      # Cryptographic access control
├── Move.toml                    # Package configuration
└── Move.lock                    # Dependency lock file
```

## Smart Contract Modules

### 1. RWA Token (`rwa_token.move`)

Non-fungible token representing unique real-world assets.

**Key Structures:**
- `RwaToken`: NFT-like object with name, symbol, URI, and issuer info
- `MintCap`: Mint authority held by the deployer

**Main Functions:**
- `mint()`: Create new RWA token and transfer to recipient
- `mint_to_tx()`: Mint token for use in programmable transactions
- Getters: `name()`, `symbol()`, `uri()`, `issuer()`, `created_at()`

**Use Case:** Represent ownership of real-world assets like property deeds, equipment, or collectibles.

---

### 2. Marketplace (`marketplace.move`)

Escrow-based marketplace for trading RWA tokens using SUI.

**Key Structures:**
- `Marketplace`: Shared object holding all listings with configurable fees
- `Listing`: Individual token listing with price and seller info

**Main Functions:**
- `list()`: List a token for sale (moves token to escrow)
- `update_price()`: Update listing price (seller only)
- `cancel()`: Cancel listing and return token to seller
- `buy()`: Purchase listed token with SUI payment

**Features:**
- **Escrow Protection**: Tokens locked in marketplace during listing
- **Fee System**: Configurable basis point fees (default 0.5%)
- **Overpayment Handling**: Automatic change return to buyers
- **Volume Tracking**: Cumulative trading volume statistics

---

### 3. Document Vault (`vault.move`)

Immutable document registry linking RWA tokens to legal documents stored on Walrus.

**Key Structures:**
- `DocumentRegistry`: Central shared registry for all documents
- `DocumentRecord`: Complete record with version history and auditors
- `DocumentVersion`: Individual document version with blob ID, hash, and metadata

**Main Functions:**
- `register_document()`: Register initial document for an RWA token
- `append_version()`: Add new version (preserves history, issuer-only)
- `endorse_document()`: Allow auditors to verify document validity
- `get_latest_blob()`: Retrieve current Walrus blob ID
- `get_access_key()`: Get encrypted access key (requires token ownership)

**Features:**
- **Immutable History**: All versions preserved for audit trail
- **Access Control**: Only issuer can add versions
- **Auditor System**: Third-party endorsements for legal compliance
- **Walrus Integration**: Documents stored on decentralized Walrus storage
- **SHA256 Verification**: File integrity checking via on-chain hashes

---

### 4. Zero-Knowledge Vault (`zk_vault.move`)

Privacy-preserving document verification using Groth16 zero-knowledge proofs.

**Key Structures:**
- `ZKDocumentRegistry`: Registry for zero-knowledge commitments
- `ZKCommitment`: Cryptographic commitment to document (no private data)
- `StoredVerifyingKey`: Reusable verification keys for circuits

**Main Functions:**
- `register_zk_commitment()`: Register document commitment without revealing content
- `verify_groth16_proof()`: Verify ownership proof using Sui's native Groth16 verifier
- `register_verifying_key()`: Store reusable verification keys on-chain
- `get_access_key()`: Retrieve encrypted key (requires token ownership)

**Features:**
- **Privacy-First**: Only commitments stored on-chain, not documents
- **Groth16 Verification**: Uses `sui::groth16` for on-chain proof verification
- **Multi-Curve Support**: BLS12-381 and BN254 elliptic curves
- **Verification Stats**: Track proof count and last verification time

**ZK Proof Scheme:**
```
Commitment = Hash(documentHash || ownerAddress || nonce)
Proof demonstrates: "I know the document that matches this commitment"
```

---

### 5. Access Control (`access_control.move`)

Cryptographic access control for encrypted documents without storing keys on-chain.

**Key Structures:**
- `AccessRegistry`: Shared registry for access records
- `AccessRecord`: Key commitment and blob reference
- `AccessProof`: Proof of ownership for access verification

**Main Functions:**
- `register_access()`: Register access control with key commitment
- `verify_and_grant_access()`: Verify token ownership and grant access
- `get_access_record()`: Read access record details

**Features:**
- **No Keys On-Chain**: Only cryptographic commitments stored
- **Automatic Transfer**: Access rights follow token ownership
- **Event-Based**: Off-chain systems monitor `AccessGranted` events
- **ZK-Friendly**: Compatible with zero-knowledge proof systems

**Key Commitment Scheme:**
```
key_commitment = hash(secret || blob_id || version_index)
```

## Setup & Deployment

### Prerequisites

- [Sui CLI](https://docs.sui.io/build/install) installed
- Sui wallet with testnet/mainnet SUI tokens
- (Optional) [Walrus CLI](https://docs.walrus.site/) for document storage

### Installation

```bash
# Clone the repository
git clone <repository-url>
cd contracts

# Build the contracts
sui move build

# Run tests
sui move test
```

### Deployment

```bash
# Deploy to testnet
sui client publish --gas-budget 100000000

# Deploy to mainnet
sui client publish --gas-budget 100000000 --network mainnet
```

After deployment, note the following object IDs:
- `MintCap` object ID (for minting RWA tokens)
- `Marketplace` shared object ID
- `DocumentRegistry` shared object ID
- `ZKDocumentRegistry` shared object ID
- `AccessRegistry` shared object ID

## Usage Examples

### Mint an RWA Token

```bash
sui client call \
  --package <PACKAGE_ID> \
  --module rwa_token \
  --function mint \
  --args <MINT_CAP_ID> "Property #123" "PROP" "https://metadata.example.com" <RECIPIENT_ADDRESS> \
  --gas-budget 10000000
```

### Register a Document

```bash
sui client call \
  --package <PACKAGE_ID> \
  --module vault \
  --function register_document \
  --args <REGISTRY_ID> <TOKEN_ADDRESS> "<WALRUS_BLOB_ID>" "<WALRUS_OBJECT_ID>" "[<FILE_HASH_BYTES>]" "Initial Property Deed" '{"encrypted":"key"}' \
  --gas-budget 10000000
```

### List Token on Marketplace

```bash
sui client call \
  --package <PACKAGE_ID> \
  --module marketplace \
  --function list \
  --args <MARKETPLACE_ID> <TOKEN_ID> 1000000000 \
  --gas-budget 10000000
```
*Note: Price is in MIST (1 SUI = 1,000,000,000 MIST)*

### Buy Listed Token

```bash
sui client call \
  --package <PACKAGE_ID> \
  --module marketplace \
  --function buy \
  --args <MARKETPLACE_ID> <LISTING_ID> <COIN_ID> \
  --gas-budget 10000000
```

### Verify ZK Proof

```bash
sui client call \
  --package <PACKAGE_ID> \
  --module zk_vault \
  --function verify_groth16_proof \
  --args <ZK_REGISTRY_ID> <TOKEN_ADDRESS> 0 "[<VK_BYTES>]" "[<PUBLIC_INPUTS>]" "[<PROOF_POINTS>]" \
  --gas-budget 20000000
```
*Note: Curve ID 0 = BLS12-381, 1 = BN254*

## Security Considerations

### Access Control
- **Token Ownership**: `get_access_key()` requires holding the RWA token object
- **Issuer Restrictions**: Only original issuer can append document versions
- **No Private Data On-Chain**: Encryption keys and documents stored off-chain

### Immutability Guarantees
- Document versions are **never deleted** (audit trail integrity)
- Commitments and records are **append-only**
- All timestamps use `epoch_timestamp_ms()` for consistency

### Privacy
- **Zero-Knowledge Proofs**: Documents verified without revelation
- **Encrypted Storage**: Documents encrypted in Walrus with on-chain key commitments
- **Hash-Based Verification**: File integrity checked via SHA256 hashes

### Best Practices
1. **Store secrets off-chain** - Never put encryption keys directly on-chain
2. **Verify blob integrity** - Always check file_hash matches downloaded content
3. **Use ZK proofs** - For sensitive documents requiring privacy
4. **Auditor verification** - Get legal professionals to endorse important documents
5. **Version everything** - Maintain complete audit trail with detailed descriptions

## Event System

All modules emit events for off-chain indexing and monitoring:

- **RWA Token**: `Minted`
- **Marketplace**: `ListingCreated`, `ListingUpdated`, `ListingCancelled`, `ListingPurchased`
- **Vault**: `DocumentRegistered`, `VersionUpdated`, `DocumentEndorsed`
- **ZK Vault**: `ZKCommitmentRegistered`, `ZKProofVerified`, `VerifyingKeyRegistered`
- **Access Control**: `AccessRecordCreated`, `AccessGranted`

## Integration with Walrus

Documents are stored on [Walrus](https://walrus.site/), a decentralized storage network:

1. **Upload**: Client encrypts document and uploads to Walrus
2. **Blob ID**: Walrus returns a unique blob ID (content-addressed)
3. **On-Chain Registration**: Store blob ID and file hash on-chain
4. **Access Control**: Token owner can retrieve encrypted key and decrypt document
5. **Verification**: Anyone can verify file integrity via on-chain hash

## Testing

```bash
# Run all tests
sui move test

# Run specific test
sui move test test_list_update_cancel_scenario

# Run with coverage
sui move test --coverage
```

## Package Configuration

**Network:** Sui Mainnet Framework  
**Edition:** 2024.beta  
**Dependencies:** Sui Framework (mainnet)

See `Move.toml` for full configuration.

## License

[Add your license here]

## Contributing

[Add contribution guidelines here]

## Support

For questions and support:
- [Documentation](https://docs.sui.io)
- [Discord/Telegram community link]
- [GitHub Issues]

---

**Built with ❤️ on Sui blockchain**
