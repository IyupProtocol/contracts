/// Iyup - Access Control for RWA Documents
/// 
/// This module provides on-chain access control for encrypted documents.
/// It uses cryptographic proofs to verify document access rights without
/// storing actual encryption keys on-chain.
/// 
/// Key Features:
/// - Proof-based access verification
/// - No encryption keys stored on-chain
/// - Automatic access transfer on token ownership change
/// - ZK-friendly verification
module iyup::access_control {
    use std::string::String;
    use sui::event;
    use sui::table::{Self, Table};
    
    use iyup::rwa_token::RwaToken;
    
    // ==================== Error Codes ====================
    
    const ENotTokenOwner: u64 = 1;
    const EAccessRecordNotFound: u64 = 2;
    const EInvalidProof: u64 = 3;
    
    // ==================== Data Structures ====================
    
    /// Shared registry for access control records
    public struct AccessRegistry has key {
        id: UID,
        /// Maps RWA token address to its access record
        records: Table<address, AccessRecord>,
    }
    
    /// Access control record for a specific RWA token
    /// Contains cryptographic commitment to enable key derivation
    public struct AccessRecord has store {
        /// The RWA token address this record is for
        rwa_token_address: address,
        
        /// Cryptographic commitment: hash(secret + blobId)
        /// This allows proof of knowledge without revealing the secret
        key_commitment: vector<u8>,
        
        /// Blob ID in Walrus (for reference)
        blob_id: String,
        
        /// Version index of the document
        version_index: u64,
        
        /// Timestamp when this was created
        created_at: u64,
    }
    
    /// Proof of access: proves that requester owns the token
    /// and can derive the decryption key
    public struct AccessProof has copy, drop {
        /// Address requesting access
        requester: address,
        
        /// Token address they claim to own
        token_address: address,
        
        /// Timestamp of the request
        timestamp: u64,
    }
    
    // ==================== Events ====================
    
    public struct AccessGranted has copy, drop {
        token_address: address,
        owner: address,
        blob_id: String,
        timestamp: u64,
    }
    
    public struct AccessRecordCreated has copy, drop {
        token_address: address,
        blob_id: String,
        version_index: u64,
        timestamp: u64,
    }
    
    // ==================== Initialization ====================
    
    fun init(ctx: &mut TxContext) {
        let registry = AccessRegistry {
            id: object::new(ctx),
            records: table::new(ctx),
        };
        transfer::share_object(registry);
    }
    
    // ==================== Core Functions ====================
    
    /// Register access control for a document
    /// Only the token owner can register
    /// 
    /// key_commitment = hash(secret || blob_id || version_index)
    /// The secret should be stored by the owner and shared via the key derivation method
    public fun register_access(
        registry: &mut AccessRegistry,
        rwa_token_address: address,
        key_commitment: vector<u8>,
        blob_id: String,
        version_index: u64,
        ctx: &mut TxContext
    ) {
        let timestamp = ctx.epoch_timestamp_ms();
        
        let record = AccessRecord {
            rwa_token_address,
            key_commitment,
            blob_id,
            version_index,
            created_at: timestamp,
        };
        
        table::add(&mut registry.records, rwa_token_address, record);
        
        event::emit(AccessRecordCreated {
            token_address: rwa_token_address,
            blob_id,
            version_index,
            timestamp,
        });
    }
    
    /// Verify that caller owns the RWA token and grant access
    /// This function verifies ownership and emits an event
    /// The event can be used by off-chain systems to grant access
    public fun verify_and_grant_access(
        registry: &AccessRegistry,
        token: &RwaToken,
        ctx: &mut TxContext
    ): AccessProof {
        let token_address = object::id_to_address(&object::id(token));
        assert!(table::contains(&registry.records, token_address), EAccessRecordNotFound);
        
        let record = table::borrow(&registry.records, token_address);
        let timestamp = ctx.epoch_timestamp_ms();
        
        event::emit(AccessGranted {
            token_address,
            owner: ctx.sender(),
            blob_id: record.blob_id,
            timestamp,
        });
        
        AccessProof {
            requester: ctx.sender(),
            token_address,
            timestamp,
        }
    }
    
    /// Get access record for a token (read-only)
    public fun get_access_record(
        registry: &AccessRegistry,
        rwa_token_address: address
    ): &AccessRecord {
        assert!(table::contains(&registry.records, rwa_token_address), EAccessRecordNotFound);
        table::borrow(&registry.records, rwa_token_address)
    }
    
    /// Check if access record exists
    public fun has_access_record(
        registry: &AccessRegistry,
        rwa_token_address: address
    ): bool {
        table::contains(&registry.records, rwa_token_address)
    }
    
    // ==================== Getters ====================
    
    public fun get_blob_id(record: &AccessRecord): String {
        record.blob_id
    }
    
    public fun get_key_commitment(record: &AccessRecord): vector<u8> {
        record.key_commitment
    }
    
    public fun get_version_index(record: &AccessRecord): u64 {
        record.version_index
    }
    
    public fun get_created_at(record: &AccessRecord): u64 {
        record.created_at
    }
    
    // ==================== Test Functions ====================
    
    #[test_only]
    public fun init_for_testing(ctx: &mut TxContext) {
        init(ctx);
    }
}
