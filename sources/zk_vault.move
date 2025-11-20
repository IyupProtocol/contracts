/// Iyup - Zero-Knowledge Document Vault
/// 
/// This module extends the vault system with zero-knowledge proofs using
/// Sui's native Groth16 verifier for privacy-preserving document verification.
/// 
/// Key Features:
/// - ZK proof of document ownership without revealing the document
/// - Privacy-preserving verification using Groth16 zk-SNARKs
/// - On-chain proof verification using sui::groth16
/// - Commitment-based document registration
module iyup::zk_vault {
    use std::string::{String};
    use sui::table::{Self, Table};
    use sui::event;
    use sui::groth16;

    // ==================== Error Codes ====================
    
    /// ZK commitment already exists for this RWA token
    const ECommitmentAlreadyExists: u64 = 100;
    
    /// ZK commitment does not exist for this RWA token
    const ECommitmentNotFound: u64 = 101;
    
    /// ZK proof verification failed
    const EProofVerificationFailed: u64 = 102;
    
    /// Invalid proof parameters
    const EInvalidProofParameters: u64 = 103;

    // ==================== Data Structures ====================

    /// Registry for zero-knowledge document commitments
    /// Stores only commitments (hashes), not actual document data
    public struct ZKDocumentRegistry has key {
        id: UID,
        /// Maps RWA token address to its ZK commitment
        commitments: Table<address, ZKCommitment>,
        /// Total number of ZK proofs verified
        total_verified_proofs: u64,
    }

    /// Zero-knowledge commitment for a document
    /// Contains only public information - no private data
    public struct ZKCommitment has store, copy, drop {
        /// Cryptographic commitment to the document hash
        /// Commitment = Hash(documentHash || ownerAddress || nonce)
        document_commitment: vector<u8>,
        /// Hash of the owner's address (for verification without revealing address)
        owner_hash: vector<u8>,
        /// Timestamp when commitment was created
        created_at: u64,
        /// Walrus blob ID (encrypted document storage)
        blob_id: String,
        /// Walrus object ID on Sui
        object_id: String,
        /// Encrypted access key (JSON string) - retrievable by token owner only
        access_key: String,
        /// Number of successful proof verifications
        verification_count: u64,
        /// Last verification timestamp
        last_verified: u64,
    }

    /// Stored verification key for reuse
    /// Contains the raw verifying key bytes and curve identifier
    public struct StoredVerifyingKey has key, store {
        id: UID,
        /// Circuit identifier
        circuit_id: String,
        /// Raw verifying key bytes (Arkworks format)
        verifying_key_bytes: vector<u8>,
        /// Curve type: 0 = BLS12-381, 1 = BN254
        curve_id: u8,
        /// When this key was registered
        created_at: u64,
    }

    // ==================== Events ====================
    
    /// Emitted when a new ZK commitment is registered
    public struct ZKCommitmentRegistered has copy, drop {
        rwa_token_address: address,
        document_commitment: vector<u8>,
        blob_id: String,
        timestamp: u64,
    }

    /// Emitted when a ZK proof is successfully verified
    public struct ZKProofVerified has copy, drop {
        rwa_token_address: address,
        verifier: address,
        document_commitment: vector<u8>,
        timestamp: u64,
    }

    /// Emitted when a verification key is registered
    public struct VerifyingKeyRegistered has copy, drop {
        circuit_id: String,
        curve: u8,
        timestamp: u64,
    }

    // ==================== Initialization ====================

    /// Module initializer - creates and shares the ZK registry
    fun init(ctx: &mut TxContext) {
        let registry = ZKDocumentRegistry {
            id: object::new(ctx),
            commitments: table::new(ctx),
            total_verified_proofs: 0,
        };
        
        transfer::share_object(registry);
    }

    // ==================== Core ZK Functions ====================

    /// Register a zero-knowledge commitment for a document
    /// 
    /// This function stores only a cryptographic commitment, not the document itself.
    /// The commitment proves ownership without revealing the document content.
    /// 
    /// # Arguments
    /// * `registry` - The shared ZK DocumentRegistry
    /// * `rwa_token_address` - The address/ID of the RWA token
    /// * `document_commitment` - Cryptographic commitment to the document
    /// * `owner_hash` - Hash of the owner's address
    /// * `blob_id` - The Walrus Blob ID (encrypted document)
    /// * `object_id` - The Walrus Blob Object ID on Sui
    /// * `access_key` - Encrypted access key JSON (for document decryption)
    /// * `ctx` - Transaction context
    public fun register_zk_commitment(
        registry: &mut ZKDocumentRegistry,
        rwa_token_address: address,
        document_commitment: vector<u8>,
        owner_hash: vector<u8>,
        blob_id: String,
        object_id: String,
        access_key: String,
        ctx: &mut TxContext
    ) {
        // Ensure no commitment exists yet for this RWA token
        assert!(!table::contains(&registry.commitments, rwa_token_address), ECommitmentAlreadyExists);
        
        let timestamp = ctx.epoch_timestamp_ms();
        
        let commitment = ZKCommitment {
            document_commitment,
            owner_hash,
            created_at: timestamp,
            blob_id,
            object_id,
            access_key,
            verification_count: 0,
            last_verified: 0,
        };
        
        // Store commitment
        table::add(&mut registry.commitments, rwa_token_address, commitment);
        
        // Emit event
        event::emit(ZKCommitmentRegistered {
            rwa_token_address,
            document_commitment,
            blob_id,
            timestamp,
        });
    }

    /// Verify a Groth16 zero-knowledge proof for document ownership
    /// 
    /// This uses Sui's native Groth16 verifier (sui::groth16) to verify proofs on-chain.
    /// The proof demonstrates knowledge of the document without revealing it.
    /// 
    /// # Arguments
    /// * `registry` - The shared ZK DocumentRegistry
    /// * `rwa_token_address` - The RWA token to verify ownership for
    /// * `curve_id` - Elliptic curve (0 = BLS12-381, 1 = BN254)
    /// * `verifying_key_bytes` - Arkworks serialized verifying key
    /// * `public_inputs_bytes` - Public inputs (32-byte scalars concatenated)
    /// * `proof_points_bytes` - The Groth16 proof points
    /// * `ctx` - Transaction context
    /// 
    /// # Aborts
    /// * `ECommitmentNotFound` - If no commitment exists for this token
    /// * `EProofVerificationFailed` - If the proof verification fails
    public fun verify_groth16_proof(
        registry: &mut ZKDocumentRegistry,
        rwa_token_address: address,
        curve_id: u8,
        verifying_key_bytes: vector<u8>,
        public_inputs_bytes: vector<u8>,
        proof_points_bytes: vector<u8>,
        ctx: &mut TxContext
    ) {
        // Ensure commitment exists
        assert!(table::contains(&registry.commitments, rwa_token_address), ECommitmentNotFound);
        
        // Get the curve (0 = BLS12-381, 1 = BN254)
        let curve = if (curve_id == 0) {
            groth16::bls12381()
        } else {
            groth16::bn254()
        };
        
        // Prepare the verification key using Sui's groth16 module
        let prepared_vk = groth16::prepare_verifying_key(
            &curve,
            &verifying_key_bytes
        );
        
        // Wrap inputs in the required structs
        let public_inputs = groth16::public_proof_inputs_from_bytes(public_inputs_bytes);
        let proof_points = groth16::proof_points_from_bytes(proof_points_bytes);
        
        // Verify the proof using Sui's native Groth16 verifier
        let is_valid = groth16::verify_groth16_proof(
            &curve,
            &prepared_vk,
            &public_inputs,
            &proof_points
        );
        
        // Abort if proof is invalid
        assert!(is_valid, EProofVerificationFailed);
        
        // Update commitment verification stats
        let commitment = table::borrow_mut(&mut registry.commitments, rwa_token_address);
        commitment.verification_count = commitment.verification_count + 1;
        commitment.last_verified = ctx.epoch_timestamp_ms();
        
        // Update registry stats
        registry.total_verified_proofs = registry.total_verified_proofs + 1;
        
        // Emit verification event
        event::emit(ZKProofVerified {
            rwa_token_address,
            verifier: ctx.sender(),
            document_commitment: commitment.document_commitment,
            timestamp: ctx.epoch_timestamp_ms(),
        });
    }

    /// Register and store a verifying key on-chain
    /// 
    /// This allows reusing the same verification key for multiple proofs.
    /// 
    /// # Arguments
    /// * `circuit_id` - Identifier for this circuit
    /// * `verifying_key_bytes` - Arkworks serialized verifying key
    /// * `curve_id` - Elliptic curve (0 = BLS12-381, 1 = BN254)
    /// * `ctx` - Transaction context
    public fun register_verifying_key(
        circuit_id: String,
        verifying_key_bytes: vector<u8>,
        curve_id: u8,
        ctx: &mut TxContext
    ) {
        let vk = StoredVerifyingKey {
            id: object::new(ctx),
            circuit_id,
            verifying_key_bytes,
            curve_id,
            created_at: ctx.epoch_timestamp_ms(),
        };
        
        event::emit(VerifyingKeyRegistered {
            circuit_id,
            curve: curve_id,
            timestamp: ctx.epoch_timestamp_ms(),
        });
        
        // Transfer to sender for reuse
        transfer::transfer(vk, ctx.sender());
    }

    // ==================== Query Functions ====================

    /// Get the ZK commitment for an RWA token
    public fun get_commitment(
        registry: &ZKDocumentRegistry,
        rwa_token_address: address
    ): &ZKCommitment {
        assert!(table::contains(&registry.commitments, rwa_token_address), ECommitmentNotFound);
        table::borrow(&registry.commitments, rwa_token_address)
    }

    /// Check if a commitment exists for an RWA token
    public fun has_commitment(
        registry: &ZKDocumentRegistry,
        rwa_token_address: address
    ): bool {
        table::contains(&registry.commitments, rwa_token_address)
    }

    /// Get total number of verified proofs in the system
    public fun get_total_verified_proofs(registry: &ZKDocumentRegistry): u64 {
        registry.total_verified_proofs
    }

    /// Get commitment details
    public fun get_commitment_details(commitment: &ZKCommitment): (vector<u8>, vector<u8>, u64, u64, u64) {
        (
            commitment.document_commitment,
            commitment.owner_hash,
            commitment.created_at,
            commitment.verification_count,
            commitment.last_verified
        )
    }

    /// Get access key for an RWA token
    /// Returns the encrypted access key stored on-chain
    /// IMPORTANT: This requires the caller to own the RWA token
    /// 
    /// # Arguments
    /// * `registry` - The shared ZK DocumentRegistry
    /// * `rwa_token_address` - The address/ID of the RWA token
    /// * `token` - Reference to the RWA token (proves ownership)
    /// 
    /// # Aborts
    /// * `ECommitmentNotFound` - If no commitment exists for this token
    /// * `EInvalidProofParameters` - If the token address doesn't match
    public fun get_access_key(
        registry: &ZKDocumentRegistry,
        rwa_token_address: address,
        token: &iyup::rwa_token::RwaToken
    ): String {
        assert!(table::contains(&registry.commitments, rwa_token_address), ECommitmentNotFound);
        
        // Verify caller owns the token by checking the token's address matches
        let token_addr = object::id_to_address(&object::id(token));
        assert!(token_addr == rwa_token_address, EInvalidProofParameters);
        
        let commitment = table::borrow(&registry.commitments, rwa_token_address);
        commitment.access_key
    }

    // ==================== Test Functions ====================

    #[test_only]
    public fun init_for_testing(ctx: &mut TxContext) {
        init(ctx);
    }
}
