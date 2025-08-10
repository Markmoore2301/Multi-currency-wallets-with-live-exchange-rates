import { describe, it, expect, beforeEach } from 'vitest';

// Mock contract interaction functions
class MultiCurrencyWallet {
  constructor() {
    this.balances = new Map();
    this.exchangeRates = new Map();
    this.oracles = new Set();
    this.supportedCurrencies = new Map([
      ['USD', { name: 'US Dollar', decimals: 2, isActive: true }],
      ['EUR', { name: 'Euro', decimals: 2, isActive: true }],
      ['BTC', { name: 'Bitcoin', decimals: 8, isActive: true }],
      ['STX', { name: 'Stacks', decimals: 6, isActive: true }]
    ]);
    this.updateCounter = 0;
    this.contractOwner = 'SP1234567890ABCDEF';
    this.oracles.add(this.contractOwner);
  }

  deposit(user, currency, amount) {
    if (!this.supportedCurrencies.has(currency)) {
      return { ok: false, error: 'CURRENCY_NOT_FOUND' };
    }
    if (amount <= 0) {
      return { ok: false, error: 'INVALID_AMOUNT' };
    }

    const key = `${user}-${currency}`;
    const currentBalance = this.balances.get(key) || 0;
    this.balances.set(key, currentBalance + amount);
    return { ok: true, value: amount };
  }

  withdraw(user, currency, amount) {
    if (!this.supportedCurrencies.has(currency)) {
      return { ok: false, error: 'CURRENCY_NOT_FOUND' };
    }
    if (amount <= 0) {
      return { ok: false, error: 'INVALID_AMOUNT' };
    }

    const key = `${user}-${currency}`;
    const currentBalance = this.balances.get(key) || 0;
    if (currentBalance < amount) {
      return { ok: false, error: 'INSUFFICIENT_BALANCE' };
    }

    this.balances.set(key, currentBalance - amount);
    return { ok: true, value: amount };
  }

  updateExchangeRate(oracle, base, quote, rate, decimals) {
    if (!this.oracles.has(oracle)) {
      return { ok: false, error: 'NOT_AUTHORIZED' };
    }
    if (!this.supportedCurrencies.has(base) || !this.supportedCurrencies.has(quote)) {
      return { ok: false, error: 'CURRENCY_NOT_FOUND' };
    }

    this.updateCounter++;
    const rateKey = `${base}-${quote}`;
    this.exchangeRates.set(rateKey, {
      rate,
      decimals,
      lastUpdated: this.updateCounter,
      updateCounter: this.updateCounter
    });
    return { ok: true, value: true };
  }

  convertCurrency(user, fromCurrency, toCurrency, amount) {
    if (fromCurrency === toCurrency) {
      return { ok: false, error: 'SAME_CURRENCY' };
    }

    const fromKey = `${user}-${fromCurrency}`;
    const toKey = `${user}-${toCurrency}`;
    const fromBalance = this.balances.get(fromKey) || 0;
    
    if (fromBalance < amount) {
      return { ok: false, error: 'INSUFFICIENT_BALANCE' };
    }

    const rateKey = `${fromCurrency}-${toCurrency}`;
    const rateData = this.exchangeRates.get(rateKey);
    
    if (!rateData) {
      return { ok: false, error: 'CURRENCY_NOT_FOUND' };
    }

    // Check staleness (more than 100 updates old)
    if (this.updateCounter - rateData.lastUpdated >= 100) {
      return { ok: false, error: 'STALE_RATE' };
    }

    const convertedAmount = Math.floor((amount * rateData.rate) / Math.pow(10, rateData.decimals));
    const toBalance = this.balances.get(toKey) || 0;

    this.balances.set(fromKey, fromBalance - amount);
    this.balances.set(toKey, toBalance + convertedAmount);

    return { ok: true, value: convertedAmount };
  }

  getBalance(user, currency) {
    const key = `${user}-${currency}`;
    return this.balances.get(key) || 0;
  }

  transfer(from, to, currency, amount) {
    const fromKey = `${from}-${currency}`;
    const toKey = `${to}-${currency}`;
    const fromBalance = this.balances.get(fromKey) || 0;
    
    if (fromBalance < amount) {
      return { ok: false, error: 'INSUFFICIENT_BALANCE' };
    }

    const toBalance = this.balances.get(toKey) || 0;
    this.balances.set(fromKey, fromBalance - amount);
    this.balances.set(toKey, toBalance + amount);

    return { ok: true, value: amount };
  }
}

describe('Multi-Currency Wallet Tests', () => {
  let wallet;
  const owner = 'SP1234567890ABCDEF';
  const user1 = 'SP1111111111111111';
  const user2 = 'SP2222222222222222';
  const oracle = owner;

  beforeEach(() => {
    wallet = new MultiCurrencyWallet();
  });

  describe('Deposit and Withdrawal', () => {
    it('should allow deposit of valid currency', () => {
      const result = wallet.deposit(user1, 'USD', 100000); // $1000.00
      expect(result.ok).toBe(true);
      expect(result.value).toBe(100000);
      expect(wallet.getBalance(user1, 'USD')).toBe(100000);
    });

    it('should reject deposit of invalid currency', () => {
      const result = wallet.deposit(user1, 'INVALID', 10000);
      expect(result.ok).toBe(false);
      expect(result.error).toBe('CURRENCY_NOT_FOUND');
    });

    it('should allow withdrawal with sufficient balance', () => {
      wallet.deposit(user1, 'USD', 100000);
      const result = wallet.withdraw(user1, 'USD', 50000);
      expect(result.ok).toBe(true);
      expect(wallet.getBalance(user1, 'USD')).toBe(50000);
    });

    it('should reject withdrawal with insufficient balance', () => {
      wallet.deposit(user1, 'USD', 50000);
      const result = wallet.withdraw(user1, 'USD', 100000);
      expect(result.ok).toBe(false);
      expect(result.error).toBe('INSUFFICIENT_BALANCE');
    });
  });

  describe('Exchange Rate Management', () => {
    it('should allow oracle to update exchange rates', () => {
      const result = wallet.updateExchangeRate(oracle, 'EUR', 'USD', 110000, 4); // 1 EUR = 1.1000 USD
      expect(result.ok).toBe(true);
      expect(wallet.updateCounter).toBe(1);
    });

    it('should reject unauthorized rate updates', () => {
      const result = wallet.updateExchangeRate(user1, 'EUR', 'USD', 110000, 4);
      expect(result.ok).toBe(false);
      expect(result.error).toBe('NOT_AUTHORIZED');
    });
  });

  describe('Currency Conversion', () => {
    beforeEach(() => {
      // Setup initial balances and rates
      wallet.deposit(user1, 'USD', 100000); // $1000.00
      wallet.deposit(user1, 'EUR', 90000);  // €900.00
      wallet.updateExchangeRate(oracle, 'EUR', 'USD', 110000, 4); // 1 EUR = 1.1000 USD
    });

    it('should convert currency with valid rate', () => {
      const result = wallet.convertCurrency(user1, 'EUR', 'USD', 50000); // Convert €500
      expect(result.ok).toBe(true);
      expect(result.value).toBe(55000); // Should get $550 (500 * 1.1)
      expect(wallet.getBalance(user1, 'EUR')).toBe(40000); // €400 remaining
      expect(wallet.getBalance(user1, 'USD')).toBe(155000); // $1000 + $550
    });

    it('should reject conversion with insufficient balance', () => {
      const result = wallet.convertCurrency(user1, 'EUR', 'USD', 100000); // Try to convert €1000
      expect(result.ok).toBe(false);
      expect(result.error).toBe('INSUFFICIENT_BALANCE');
    });

    it('should reject conversion of same currency', () => {
      const result = wallet.convertCurrency(user1, 'USD', 'USD', 10000);
      expect(result.ok).toBe(false);
      expect(result.error).toBe('SAME_CURRENCY');
    });

    it('should reject conversion with stale rates', () => {
      // Simulate many updates to make rate stale
      for (let i = 0; i < 101; i++) {
        wallet.updateCounter++;
      }
      
      const result = wallet.convertCurrency(user1, 'EUR', 'USD', 10000);
      expect(result.ok).toBe(false);
      expect(result.error).toBe('STALE_RATE');
    });
  });

  describe('Transfer Between Users', () => {
    beforeEach(() => {
      wallet.deposit(user1, 'USD', 100000); // $1000.00
    });

    it('should transfer currency between users', () => {
      const result = wallet.transfer(user1, user2, 'USD', 30000); // Transfer $300
      expect(result.ok).toBe(true);
      expect(wallet.getBalance(user1, 'USD')).toBe(70000); // $700 remaining
      expect(wallet.getBalance(user2, 'USD')).toBe(30000); // $300 received
    });

    it('should reject transfer with insufficient balance', () => {
      const result = wallet.transfer(user1, user2, 'USD', 150000); // Try to transfer $1500
      expect(result.ok).toBe(false);
      expect(result.error).toBe('INSUFFICIENT_BALANCE');
    });
  });

  describe('Multiple Currency Operations', () => {
    beforeEach(() => {
      // Setup multiple currencies
      wallet.deposit(user1, 'USD', 100000);
      wallet.deposit(user1, 'EUR', 80000);
      wallet.deposit(user1, 'BTC', 5000000); // 0.05 BTC
      
      // Setup exchange rates
      wallet.updateExchangeRate(oracle, 'EUR', 'USD', 110000, 4); // 1 EUR = 1.1 USD
      wallet.updateExchangeRate(oracle, 'BTC', 'USD', 4500000, 2); // 1 BTC = 45000 USD
    });

    it('should handle multiple currency deposits', () => {
      expect(wallet.getBalance(user1, 'USD')).toBe(100000);
      expect(wallet.getBalance(user1, 'EUR')).toBe(80000);
      expect(wallet.getBalance(user1, 'BTC')).toBe(5000000);
    });

    it('should convert between different currency pairs', () => {
      // Convert some EUR to USD
      const eurResult = wallet.convertCurrency(user1, 'EUR', 'USD', 20000); // €200
      expect(eurResult.ok).toBe(true);
      expect(eurResult.value).toBe(22000); // $220

      // Convert some BTC to USD  
      const btcResult = wallet.convertCurrency(user1, 'BTC', 'USD', 1000000); // 0.01 BTC
      expect(btcResult.ok).toBe(true);
      expect(btcResult.value).toBe(450000); // $4500
    });
  });
});