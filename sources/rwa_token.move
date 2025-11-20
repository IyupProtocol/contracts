/// Iyup - RWA Token (non-fungible, one-per-asset)
///
/// Minimal non-fungible RWA token that can be minted by the deployer
/// and traded on the marketplace. Each token represents a unique real-world
/// asset entry and is compatible with the vault via its object address.
module iyup::rwa_token {
    use std::string::String;
    use sui::event;

    /// Mint authority. Held by the deployer.
    public struct MintCap has key, store {
        id: UID,
        issuer: address,
    }

    /// A unique RWA token (NFT-like object)
    public struct RwaToken has key, store {
        id: UID,
        /// Human-readable name of the asset (e.g., "Property #123")
        name: String,
        /// Short symbol (e.g., "PROP")
        symbol: String,
        /// Metadata URI (off-chain pointer to public info; sensitive docs stay encrypted in Walrus)
        uri: String,
        /// Original issuer/creator address
        issuer: address,
        /// Creation timestamp (ms)
        created_at: u64,
    }

    // ==================== Events ====================

    public struct Minted has copy, drop {
        recipient: address,
        issuer: address,
        timestamp: u64,
    }

    // ==================== Initialization ====================

    /// Initialize the module and hand the MintCap to the publisher (tx sender).
    fun init(ctx: &mut TxContext) {
        let cap = MintCap { id: object::new(ctx), issuer: ctx.sender() };
        transfer::public_transfer(cap, ctx.sender());
    }

    // ==================== Minting ====================

    /// Mint a new RWA token to `recipient`.
    /// Requires holding a reference to the MintCap.
    entry fun mint(
        _cap: &MintCap,
        name: String,
        symbol: String,
        uri: String,
        recipient: address,
        ctx: &mut TxContext
    ) {
        let token = RwaToken {
            id: object::new(ctx),
            name,
            symbol,
            uri,
            issuer: ctx.sender(),
            created_at: ctx.epoch_timestamp_ms(),
        };
        event::emit(Minted {
            recipient,
            issuer: ctx.sender(),
            timestamp: token.created_at,
        });
        transfer::public_transfer(token, recipient);
    }

    /// Mint a new RWA token and return it to the current transaction
    /// (no transfer). Useful for composing with marketplace::list in the
    /// same programmable transaction so the token never lands in a wallet.
    public fun mint_to_tx(
        _cap: &MintCap,
        name: String,
        symbol: String,
        uri: String,
        ctx: &mut TxContext
    ): RwaToken {
        RwaToken {
            id: object::new(ctx),
            name,
            symbol,
            uri,
            issuer: ctx.sender(),
            created_at: ctx.epoch_timestamp_ms(),
        }
    }

    // ==================== Getters ====================

    public fun name(token: &RwaToken): String { token.name }
    public fun symbol(token: &RwaToken): String { token.symbol }
    public fun uri(token: &RwaToken): String { token.uri }
    public fun issuer(token: &RwaToken): address { token.issuer }
    public fun created_at(token: &RwaToken): u64 { token.created_at }

    // ==================== Tests ====================

    #[test]
    fun test_mint_rwa_token_scenario() {
        use sui::test_scenario as ts;
        let mut s = ts::begin(@0xA);
        let sender = ts::sender(&s);
        let ctx = ts::ctx(&mut s);
        let cap = MintCap { id: object::new(ctx), issuer: sender };
        mint(&cap, "Asset #1", "AST", "ipfs://metadata", sender, ctx);
        transfer::public_transfer(cap, sender);
        ts::end(s);
    }

    #[test_only]
    public fun test_mint_local(name: String, symbol: String, uri: String, ctx: &mut TxContext): RwaToken {
        RwaToken {
            id: object::new(ctx),
            name,
            symbol,
            uri,
            issuer: ctx.sender(),
            created_at: ctx.epoch_timestamp_ms(),
        }
    }
}
