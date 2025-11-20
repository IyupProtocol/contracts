/// Iyup - RWA Marketplace
///
/// Simple escrow marketplace to list, update, cancel, and buy RWA tokens using SUI as payment.
/// Tokens are moved into marketplace custody on listing and transferred to buyer on purchase.
module iyup::marketplace {
    use std::string::String;
    use sui::table::{Self, Table};
    use sui::event;
    use sui::coin::{Self, Coin};
    use sui::sui::SUI;

    use iyup::rwa_token::RwaToken;

    // ==================== Errors ====================
    const EPriceZero: u64 = 1;
    const ENotSeller: u64 = 2;
    const EListingNotFound: u64 = 3;
    const EInsufficientPayment: u64 = 4;

    // ==================== Data Structures ====================

    /// Shared marketplace object holding all listings
    public struct Marketplace has key {
        id: UID,
        listings: Table<u64, Listing>,
        next_id: u64,
        fee_bps: u64,           // e.g., 50 => 0.50%
        fee_recipient: address, // where protocol fees are sent
        total_volume: u64,      // cumulative traded volume in MIST
    }

    /// Listing stored inside the marketplace table
    public struct Listing has store {
        id: u64,
        seller: address,
        price: u64,          // in MIST (1 SUI = 10^9 MIST)
        token: RwaToken,     // escrowed token
        created_at: u64,
    }

    // ==================== Events ====================

    public struct ListingCreated has copy, drop {
        id: u64,
        seller: address,
        price: u64,
        token_id: address,
        timestamp: u64,
    }

    public struct ListingUpdated has copy, drop {
        id: u64,
        price: u64,
        timestamp: u64,
    }

    public struct ListingCancelled has copy, drop {
        id: u64,
        seller: address,
        timestamp: u64,
    }

    public struct ListingPurchased has copy, drop {
        id: u64,
        seller: address,
        buyer: address,
        price: u64,
        fee_paid: u64,
        timestamp: u64,
    }

    // ==================== Initialization ====================

    /// Create and share a Marketplace with a default fee of 0.5% (50 bps).
    fun init(ctx: &mut TxContext) {
        let m = Marketplace {
            id: object::new(ctx),
            listings: table::new(ctx),
            next_id: 1,
            fee_bps: 50,
            fee_recipient: ctx.sender(),
            total_volume: 0,
        };
        transfer::share_object(m);
    }

    // ==================== Core Actions ====================

    /// List a token for sale at `price` MIST. Token moves into escrow.
    public fun list(
        market: &mut Marketplace,
        token: RwaToken,
        price: u64,
        _ctx: &mut TxContext
    ) {
        assert!(price > 0, EPriceZero);
        let id = market.next_id;
        market.next_id = id + 1;

        let listing = Listing {
            id,
            seller: _ctx.sender(),
            price,
            token,
            created_at: _ctx.epoch_timestamp_ms(),
        };

        // Extract token_id before moving listing into table
        let token_id = object::id_to_address(&object::id(&listing.token));
        table::add(&mut market.listings, id, listing);
        event::emit(ListingCreated { id, seller: _ctx.sender(), price, token_id, timestamp: _ctx.epoch_timestamp_ms() });
    }

    /// Update the price of an active listing.
    public fun update_price(
        market: &mut Marketplace,
        id: u64,
        new_price: u64,
        _ctx: &mut TxContext
    ) {
        assert!(table::contains(&market.listings, id), EListingNotFound);
        assert!(new_price > 0, EPriceZero);
        let listing = table::borrow_mut(&mut market.listings, id);
        assert!(listing.seller == _ctx.sender(), ENotSeller);
        listing.price = new_price;
        event::emit(ListingUpdated { id, price: new_price, timestamp: _ctx.epoch_timestamp_ms() });
    }

    /// Cancel a listing and return the token to the seller.
    public fun cancel(
        market: &mut Marketplace,
        id: u64,
        _ctx: &mut TxContext
    ) {
        assert!(table::contains(&market.listings, id), EListingNotFound);
        let listing = table::remove(&mut market.listings, id);
        assert!(listing.seller == _ctx.sender(), ENotSeller);
        let Listing { id: _, seller, price: _, token, created_at: _ } = listing;
        event::emit(ListingCancelled { id, seller, timestamp: _ctx.epoch_timestamp_ms() });
        transfer::public_transfer(token, seller);
    }

    /// Buy a listed token by paying with SUI coins. Any overpayment is returned to the buyer.
    entry fun buy(
        market: &mut Marketplace,
        id: u64,
        mut payment: Coin<SUI>,
        ctx: &mut TxContext
    ) {
        assert!(table::contains(&market.listings, id), EListingNotFound);
        let listing = table::remove(&mut market.listings, id);
        let Listing { id: _, seller, price, token, created_at: _ } = listing;
        let buyer = ctx.sender();
        assert!(coin::value(&payment) >= price, EInsufficientPayment);

        // Handle overpayment: return change to buyer
        let total_in = coin::value(&payment);
        if (total_in > price) {
            let change_amt = total_in - price;
            let change = coin::split(&mut payment, change_amt, ctx);
            transfer::public_transfer(change, buyer);
        };

        // Now `payment` holds exactly `price`
        let fee = price * market.fee_bps / 10000;
        let seller_amt = price - fee;

        // Split fee from payment and transfer
        if (fee > 0) {
            let fee_coin = coin::split(&mut payment, fee, ctx);
            transfer::public_transfer(fee_coin, market.fee_recipient);
        };

        // Remaining `payment` is seller amount
        if (seller_amt > 0) {
            transfer::public_transfer(payment, seller);
        } else {
            coin::destroy_zero(payment);
        };

        // Transfer the token to buyer
        transfer::public_transfer(token, buyer);

        market.total_volume = market.total_volume + price;
        event::emit(ListingPurchased {
            id,
            seller,
            buyer,
            price,
            fee_paid: fee,
            timestamp: ctx.epoch_timestamp_ms(),
        });
    }

    // ==================== Views ====================

    public fun get_total_volume(market: &Marketplace): u64 { market.total_volume }
    public fun get_fee_bps(market: &Marketplace): u64 { market.fee_bps }
    public fun get_next_id(market: &Marketplace): u64 { market.next_id }

    /// Returns true if a listing exists
    public fun has_listing(market: &Marketplace, id: u64): bool {
        table::contains(&market.listings, id)
    }

    /// Read-only accessor for price; aborts if listing missing
    public fun get_price(market: &Marketplace, id: u64): u64 {
        let l = table::borrow(&market.listings, id);
        l.price
    }

    /// Read-only accessor for seller; aborts if listing missing
    public fun get_seller(market: &Marketplace, id: u64): address {
        let l = table::borrow(&market.listings, id);
        l.seller
    }

    /// Get the token object address for a listing
    public fun get_listing_token_id(market: &Marketplace, id: u64): address {
        let l = table::borrow(&market.listings, id);
        object::id_to_address(&object::id(&l.token))
    }

    /// Get token name from a listing
    public fun get_listing_token_name(market: &Marketplace, id: u64): String {
        let l = table::borrow(&market.listings, id);
        iyup::rwa_token::name(&l.token)
    }

    /// Get token symbol from a listing
    public fun get_listing_token_symbol(market: &Marketplace, id: u64): String {
        let l = table::borrow(&market.listings, id);
        iyup::rwa_token::symbol(&l.token)
    }

    /// Get token URI from a listing
    public fun get_listing_token_uri(market: &Marketplace, id: u64): String {
        let l = table::borrow(&market.listings, id);
        iyup::rwa_token::uri(&l.token)
    }

    // ==================== Tests ====================

    #[test]
    fun test_list_update_cancel_scenario() {
        use sui::test_scenario as ts;

        let mut s = ts::begin(@0xA);
        let admin = ts::sender(&s);
        let ctx = ts::ctx(&mut s);

        // Fresh marketplace
        let mut market = Marketplace {
            id: object::new(ctx),
            listings: table::new(ctx),
            next_id: 1,
            fee_bps: 50,
            fee_recipient: admin,
            total_volume: 0,
        };

        // Create a sample token to list (via test-only constructor)
        let token = iyup::rwa_token::test_mint_local(
            "Property #A",
            "PROP",
            "https://example.com/meta.json",
            ctx,
        );

        // List at price=1
        list(&mut market, token, 1, ctx);
        assert!(has_listing(&market, 1), 0);
        assert!(get_price(&market, 1) == 1, 1);

        // Update price
        update_price(&mut market, 1, 2, ctx);
        assert!(get_price(&market, 1) == 2, 2);

        // Cancel
        cancel(&mut market, 1, ctx);
        assert!(!has_listing(&market, 1), 3);

        // Consume the market object (share it) to avoid unused value error
        transfer::share_object(market);

        // End the scenario to consume it (Scenario lacks drop ability)
        ts::end(s);
    }


}
