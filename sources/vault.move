/// Iyup - Decentralized RWA Document Vault
/// 
/// This module provides a secure, immutable, and auditable system for linking
/// Real World Asset (RWA) tokens on Sui with their legal documents stored on Walrus.
/// 
/// Key Features:
/// - Immutable document registration with version history
/// - Auditor endorsement system for document verification
/// - Integration with Walrus decentralized storage via blob IDs
/// - Full audit trail with timestamps and file hashes
module iyup::vault {
    use std::string::{String};
    use sui::table::{Self, Table};
    use sui::event;

    // ==================== Error Codes ====================
    
    /// Document already exists for this RWA token
    const EDocumentAlreadyExists: u64 = 1;
    
    /// Document does not exist for this RWA token
    const EDocumentNotFound: u64 = 2;
    
    /// Only the original issuer can perform this action
    const ENotAuthorized: u64 = 3;
    
    /// Auditor has already endorsed this document
    const EAlreadyEndorsed: u64 = 4;
    
    /// No versions exist for this document
    const ENoVersions: u64 = 5;

    // ==================== Data Structures ====================

    /// Central registry that stores all document records
    /// This is a shared object accessible to all participants
    public struct DocumentRegistry has key {
        id: UID,
        /// Maps RWA token address to its DocumentRecord
        /// Using Table for scalability (can handle millions of records)
        records: Table<address, DocumentRecord>,
        /// Total number of documents registered
        total_documents: u64,
    }

    /// Complete record for a single RWA token's documentation
    /// Stores all versions and audit information
    public struct DocumentRecord has store {
        /// The RWA token address this document belongs to
        rwa_token_address: address,
        /// Address of the entity who originally registered the document
        issuer: address,
        /// Index of the current/latest version (0-based)
        current_version: u64,
        /// Complete version history for audit trail
        /// Never delete old versions - immutability is key for legal compliance
        versions: vector<DocumentVersion>,
        /// List of auditors who have verified this document
        /// Can be law firms, notaries, or compliance officers
        auditors: vector<address>,
        /// Encrypted access key for the initial version (retrievable by token owner)
        access_key: String,
        /// Timestamp when the document was first registered
        created_at: u64,
    }

    /// Represents a single version of a document
    /// Each version is immutable once created
    public struct DocumentVersion has store, copy, drop {
        /// Walrus Blob ID - the decentralized storage reference
        blob_id: String,
        /// Walrus Blob Object ID on Sui - for viewing on Suiscan
        object_id: String,
        /// SHA256 hash of the original file for integrity verification
        /// Used to prove the file hasn't been tampered with
        file_hash: vector<u8>,
        /// Encrypted access key for this version (if applicable)
        access_key: String,
        /// Unix timestamp when this version was uploaded
        timestamp: u64,
        /// Human-readable description of this version
        /// e.g., "Initial Property Deed", "Amendment 1 - Ownership Transfer"
        description: String,
    }

    // ==================== Events ====================
    
    /// Emitted when a new document is registered
    public struct DocumentRegistered has copy, drop {
        rwa_token_address: address,
        issuer: address,
        blob_id: String,
        object_id: String,
        timestamp: u64,
    }

    /// Emitted when a new version is added to an existing document
    public struct VersionUpdated has copy, drop {
        rwa_token_address: address,
        version_index: u64,
        blob_id: String,
        object_id: String,
        timestamp: u64,
    }

    /// Emitted when an auditor endorses a document
    public struct DocumentEndorsed has copy, drop {
        rwa_token_address: address,
        auditor: address,
        timestamp: u64,
    }

    // ==================== Initialization ====================

    /// Module initializer - creates and shares the DocumentRegistry
    /// This runs once when the module is published
    fun init(ctx: &mut TxContext) {
        let registry = DocumentRegistry {
            id: object::new(ctx),
            records: table::new(ctx),
            total_documents: 0,
        };
        
        // Share the registry so anyone can read it
        transfer::share_object(registry);
    }

    // ==================== Core Functions ====================

    /// Register a new document for an RWA token
    /// 
    /// This function creates the initial document record with version 0.
    /// Only call this once per RWA token - use append_version for updates.
    /// 
    /// # Arguments
    /// * `registry` - The shared DocumentRegistry
    /// * `rwa_token_address` - The address/ID of the RWA token
    /// * `blob_id` - The Walrus Blob ID where the document is stored
    /// * `object_id` - The Walrus Blob Object ID on Sui
    /// * `file_hash` - SHA256 hash of the document file
    /// * `description` - Description of this initial version
    /// * `access_key` - Encrypted access key JSON (for document decryption)
    /// * `ctx` - Transaction context
    /// 
    /// # Aborts
    /// * `EDocumentAlreadyExists` - If a document already exists for this token
    public fun register_document(
        registry: &mut DocumentRegistry,
        rwa_token_address: address,
        blob_id: String,
        object_id: String,
        file_hash: vector<u8>,
        description: String,
        access_key: String,
        ctx: &mut TxContext
    ) {
        // Ensure no document exists yet for this RWA token
        assert!(!table::contains(&registry.records, rwa_token_address), EDocumentAlreadyExists);
        
        let issuer = ctx.sender();
        let timestamp = ctx.epoch_timestamp_ms();
        
        // Create the first version
        let initial_version = DocumentVersion {
            blob_id,
            object_id,
            file_hash,
            access_key,
            timestamp,
            description,
        };
        
        // Create the document record
        let mut versions_vec = vector::empty<DocumentVersion>();
        vector::push_back(&mut versions_vec, initial_version);
        
        let record = DocumentRecord {
            rwa_token_address,
            issuer,
            current_version: 0,
            versions: versions_vec,
            auditors: vector::empty<address>(),
            access_key,
            created_at: timestamp,
        };
        
        // Store in registry
        table::add(&mut registry.records, rwa_token_address, record);
        registry.total_documents = registry.total_documents + 1;
        
        // Emit event for indexers
        event::emit(DocumentRegistered {
            rwa_token_address,
            issuer,
            blob_id: initial_version.blob_id,
            object_id: initial_version.object_id,
            timestamp,
        });
    }

    /// Append a new version to an existing document
    /// 
    /// This preserves all previous versions for audit trail purposes.
    /// Only the original issuer can add new versions (access control).
    /// 
    /// # Arguments
    /// * `registry` - The shared DocumentRegistry
    /// * `rwa_token_address` - The address/ID of the RWA token
    /// * `blob_id` - The Walrus Blob ID for the new version
    /// * `object_id` - The Walrus Blob Object ID on Sui
    /// * `file_hash` - SHA256 hash of the new document file
    /// * `description` - Description of this new version
    /// * `access_key` - Encrypted access key for this version
    /// * `ctx` - Transaction context
    /// 
    /// # Aborts
    /// * `EDocumentNotFound` - If no document exists for this token
    /// * `ENotAuthorized` - If caller is not the original issuer
    public fun append_version(
        registry: &mut DocumentRegistry,
        rwa_token_address: address,
        blob_id: String,
        object_id: String,
        file_hash: vector<u8>,
        description: String,
        access_key: String,
        ctx: &mut TxContext
    ) {
        // Ensure document exists
        assert!(table::contains(&registry.records, rwa_token_address), EDocumentNotFound);
        
        let record = table::borrow_mut(&mut registry.records, rwa_token_address);
        
        // Access control: only the issuer can add versions
        assert!(record.issuer == ctx.sender(), ENotAuthorized);
        
        let timestamp = ctx.epoch_timestamp_ms();
        
        // Create new version
        let new_version = DocumentVersion {
            blob_id,
            object_id,
            file_hash,
            access_key,
            timestamp,
            description,
        };
        
        // Append to versions vector
        vector::push_back(&mut record.versions, new_version);
        
        // Update current version index
        record.current_version = record.current_version + 1;
        
        // Emit event
        event::emit(VersionUpdated {
            rwa_token_address,
            version_index: record.current_version,
            blob_id: new_version.blob_id,
            object_id: new_version.object_id,
            timestamp,
        });
    }

    /// Allow an auditor to endorse/verify a document
    /// 
    /// Auditors are third parties (law firms, notaries, compliance officers)
    /// who verify that the document is legally valid and accurate.
    /// An auditor can only endorse a document once.
    /// 
    /// # Arguments
    /// * `registry` - The shared DocumentRegistry
    /// * `rwa_token_address` - The address/ID of the RWA token
    /// * `ctx` - Transaction context
    /// 
    /// # Aborts
    /// * `EDocumentNotFound` - If no document exists for this token
    /// * `EAlreadyEndorsed` - If this auditor has already endorsed
    public fun endorse_document(
        registry: &mut DocumentRegistry,
        rwa_token_address: address,
        ctx: &mut TxContext
    ) {
        // Ensure document exists
        assert!(table::contains(&registry.records, rwa_token_address), EDocumentNotFound);
        
        let record = table::borrow_mut(&mut registry.records, rwa_token_address);
        let auditor = ctx.sender();
        
        // Check if auditor has already endorsed
        assert!(!vector::contains(&record.auditors, &auditor), EAlreadyEndorsed);
        
        // Add auditor to the list
        vector::push_back(&mut record.auditors, auditor);
        
        let timestamp = ctx.epoch_timestamp_ms();
        
        // Emit event
        event::emit(DocumentEndorsed {
            rwa_token_address,
            auditor,
            timestamp,
        });
    }

    // ==================== View Functions ====================

    /// Get the latest Walrus Blob ID for a given RWA token
    /// 
    /// This is a convenience function for quick lookups.
    /// Returns the blob_id of the current version.
    /// 
    /// # Arguments
    /// * `registry` - The shared DocumentRegistry
    /// * `rwa_token_address` - The address/ID of the RWA token
    /// 
    /// # Returns
    /// * The Walrus Blob ID as a String
    /// 
    /// # Aborts
    /// * `EDocumentNotFound` - If no document exists for this token
    /// * `ENoVersions` - If the document has no versions (should never happen)
    public fun get_latest_blob(
        registry: &DocumentRegistry,
        rwa_token_address: address
    ): String {
        assert!(table::contains(&registry.records, rwa_token_address), EDocumentNotFound);
        
        let record = table::borrow(&registry.records, rwa_token_address);
        assert!(vector::length(&record.versions) > 0, ENoVersions);
        
        let latest_version = vector::borrow(&record.versions, record.current_version);
        latest_version.blob_id
    }

    /// Get the access key for an RWA token
    /// Returns the encrypted access key from the initial registration
    /// IMPORTANT: This requires the caller to own the RWA token
    /// 
    /// # Arguments
    /// * `registry` - The shared DocumentRegistry
    /// * `rwa_token_address` - The address/ID of the RWA token
    /// * `token` - Reference to the RWA token (proves ownership)
    /// 
    /// # Returns
    /// * The encrypted access key as a String
    /// 
    /// # Aborts
    /// * `EDocumentNotFound` - If no document exists for this token
    public fun get_access_key(
        registry: &DocumentRegistry,
        rwa_token_address: address,
        token: &iyup::rwa_token::RwaToken
    ): String {
        assert!(table::contains(&registry.records, rwa_token_address), EDocumentNotFound);
        
        // Verify caller owns the token by checking the token's address matches
        let token_addr = object::id_to_address(&object::id(token));
        assert!(token_addr == rwa_token_address, ENotAuthorized);
        
        let record = table::borrow(&registry.records, rwa_token_address);
        record.access_key
    }

    /// Get the latest file hash for a given RWA token
    /// Returns the file_hash of the current version as a vector<u8>
    /// Aborts if the document is not found or has no versions
    public fun get_latest_file_hash(
        registry: &DocumentRegistry,
        rwa_token_address: address
    ): vector<u8> {
        assert!(table::contains(&registry.records, rwa_token_address), EDocumentNotFound);

        let record = table::borrow(&registry.records, rwa_token_address);
        assert!(vector::length(&record.versions) > 0, ENoVersions);

        let latest_version = vector::borrow(&record.versions, record.current_version);
        latest_version.file_hash
    }

    /// Get the complete document record for an RWA token
    /// 
    /// Returns all information including all versions and auditors.
    /// Useful for displaying full audit trail.
    /// 
    /// # Arguments
    /// * `registry` - The shared DocumentRegistry
    /// * `rwa_token_address` - The address/ID of the RWA token
    /// 
    /// # Returns
    /// * Reference to the DocumentRecord
    /// 
    /// # Aborts
    /// * `EDocumentNotFound` - If no document exists for this token
    public fun get_document_record(
        registry: &DocumentRegistry,
        rwa_token_address: address
    ): &DocumentRecord {
        assert!(table::contains(&registry.records, rwa_token_address), EDocumentNotFound);
        table::borrow(&registry.records, rwa_token_address)
    }

    /// Check if a document exists for a given RWA token
    /// 
    /// # Arguments
    /// * `registry` - The shared DocumentRegistry
    /// * `rwa_token_address` - The address/ID of the RWA token
    /// 
    /// # Returns
    /// * true if document exists, false otherwise
    public fun document_exists(
        registry: &DocumentRegistry,
        rwa_token_address: address
    ): bool {
        table::contains(&registry.records, rwa_token_address)
    }

    /// Get the total number of documents in the registry
    /// 
    /// # Arguments
    /// * `registry` - The shared DocumentRegistry
    /// 
    /// # Returns
    /// * Total count of registered documents
    public fun get_total_documents(registry: &DocumentRegistry): u64 {
        registry.total_documents
    }

    // ==================== Getter Functions for DocumentRecord ====================
    
    /// Get the issuer address from a document record
    public fun get_issuer(record: &DocumentRecord): address {
        record.issuer
    }

    /// Get the current version index from a document record
    public fun get_current_version(record: &DocumentRecord): u64 {
        record.current_version
    }

    /// Get the number of versions from a document record
    public fun get_version_count(record: &DocumentRecord): u64 {
        vector::length(&record.versions)
    }

    /// Get the number of auditors who endorsed a document record
    public fun get_auditor_count(record: &DocumentRecord): u64 {
        vector::length(&record.auditors)
    }

    /// Get the creation timestamp from a document record
    public fun get_created_at(record: &DocumentRecord): u64 {
        record.created_at
    }

    /// Get a specific version by index from a document record
    /// 
    /// # Aborts if index is out of bounds
    public fun get_version_at(record: &DocumentRecord, index: u64): &DocumentVersion {
        vector::borrow(&record.versions, index)
    }

    /// Check if an address has endorsed a document
    public fun is_endorsed_by(record: &DocumentRecord, auditor: address): bool {
        vector::contains(&record.auditors, &auditor)
    }

    // ==================== Getter Functions for DocumentVersion ====================

    /// Get the blob_id from a document version
    public fun get_blob_id(version: &DocumentVersion): String {
        version.blob_id
    }

    /// Get the file_hash from a document version
    public fun get_file_hash(version: &DocumentVersion): vector<u8> {
        version.file_hash
    }

    /// Get the timestamp from a document version
    public fun get_timestamp(version: &DocumentVersion): u64 {
        version.timestamp
    }

    /// Get the description from a document version
    public fun get_description(version: &DocumentVersion): String {
        version.description
    }

    // ==================== Test Helper Functions ====================
    
    #[test_only]
    /// Create a DocumentRegistry for testing
    public fun init_for_testing(ctx: &mut TxContext) {
        init(ctx);
    }
}
