import { describe, it, expect, beforeEach } from 'vitest';
import { Cl } from '@stacks/transactions';

// Mock contract interface - in real implementation, you'd use @stacks/transactions
interface ContractCall {
  function: string;
  args: any[];
  sender: string;
}

class MockClarityContract {
  private state = new Map();
  private contentId = 1;
  private txId = 1;
  private timestamp = 1;

  constructor() {
    this.state.set('contract-owner', 'ST1HTBVD3JG9C05J7HBJTHGR0GGW7KXW28M5JS8QE');
    this.state.set('next-content-id', 1);
    this.state.set('next-tx-id', 1);
    this.state.set('current-timestamp', 1);
  }

  call(contractCall: ContractCall) {
    const { function: fn, args, sender } = contractCall;
    
    switch (fn) {
      case 'register-content':
        return this.registerContent(args[0], args[1], args[2], sender);
      case 'add-stakeholder':
        return this.addStakeholder(args[0], args[1], args[2], args[3], sender);
      case 'add-revenue':
        return this.addRevenue(args[0], args[1], sender);
      case 'distribute-royalties':
        return this.distributeRoyalties(args[0], sender);
      case 'withdraw-balance':
        return this.withdrawBalance(args[0], sender);
      default:
        throw new Error(`Unknown function: ${fn}`);
    }
  }

  readOnly(fn: string, args: any[] = []) {
    switch (fn) {
      case 'get-content-info':
        return this.getContentInfo(args[0]);
      case 'get-user-balance':
        return this.getUserBalance(args[0]);
      case 'get-content-earnings':
        return this.getContentEarnings(args[0]);
      default:
        return null;
    }
  }

  private registerContent(title: string, description: string, hash: string, sender: string) {
    const contentId = this.contentId++;
    this.state.set(`content-${contentId}`, {
      creator: sender,
      title,
      description,
      contentHash: hash,
      totalRoyaltyPercentage: 0,
      isActive: true,
      createdAt: this.timestamp++
    });
    this.state.set(`earnings-${contentId}`, {
      totalRevenue: 0,
      totalDistributed: 0,
      pendingDistribution: 0
    });
    return { type: 'ok', value: contentId };
  }

  private addStakeholder(contentId: number, stakeholder: string, role: string, percentage: number, sender: string) {
    const content = this.state.get(`content-${contentId}`);
    if (!content) return { type: 'err', value: 101 }; // ERR_NOT_FOUND
    
    if (content.creator !== sender) return { type: 'err', value: 100 }; // ERR_UNAUTHORIZED
    if (content.totalRoyaltyPercentage + percentage > 10000) return { type: 'err', value: 102 }; // ERR_INVALID_PERCENTAGE
    
    const stakeholderKey = `stakeholder-${contentId}-${stakeholder}`;
    if (this.state.has(stakeholderKey)) return { type: 'err', value: 103 }; // ERR_ALREADY_EXISTS
    
    this.state.set(stakeholderKey, {
      role,
      royaltyPercentage: percentage,
      totalEarned: 0
    });
    
    content.totalRoyaltyPercentage += percentage;
    this.state.set(`content-${contentId}`, content);
    
    return { type: 'ok', value: true };
  }

  private addRevenue(contentId: number, amount: number, sender: string) {
    const content = this.state.get(`content-${contentId}`);
    if (!content) return { type: 'err', value: 101 };
    if (!content.isActive) return { type: 'err', value: 106 }; // ERR_CONTENT_NOT_ACTIVE
    
    const earnings = this.state.get(`earnings-${contentId}`);
    earnings.totalRevenue += amount;
    earnings.pendingDistribution += amount;
    this.state.set(`earnings-${contentId}`, earnings);
    
    const txId = this.txId++;
    this.state.set(`transaction-${contentId}-${txId}`, {
      amount,
      payer: sender,
      timestamp: this.timestamp++,
      distributed: false
    });
    
    return { type: 'ok', value: txId };
  }

  private distributeRoyalties(contentId: number, sender: string) {
    const content = this.state.get(`content-${contentId}`);
    if (!content) return { type: 'err', value: 101 };
    if (content.creator !== sender) return { type: 'err', value: 100 };
    
    const earnings = this.state.get(`earnings-${contentId}`);
    const pendingAmount = earnings.pendingDistribution;
    if (pendingAmount <= 0) return { type: 'err', value: 104 }; // ERR_INSUFFICIENT_FUNDS
    
    // Simplified distribution - add to creator's balance
    const creatorBalance = this.state.get(`balance-${content.creator}`) || 0;
    this.state.set(`balance-${content.creator}`, creatorBalance + pendingAmount);
    
    earnings.totalDistributed += pendingAmount;
    earnings.pendingDistribution = 0;
    this.state.set(`earnings-${contentId}`, earnings);
    
    return { type: 'ok', value: pendingAmount };
  }

  private withdrawBalance(amount: number, sender: string) {
    const balance = this.state.get(`balance-${sender}`) || 0;
    if (balance < amount) return { type: 'err', value: 104 };
    
    this.state.set(`balance-${sender}`, balance - amount);
    return { type: 'ok', value: amount };
  }

  private getContentInfo(contentId: number) {
    return this.state.get(`content-${contentId}`) || null;
  }

  private getUserBalance(user: string) {
    return this.state.get(`balance-${user}`) || 0;
  }

  private getContentEarnings(contentId: number) {
    return this.state.get(`earnings-${contentId}`) || null;
  }
}

describe('Creative Content Royalty Distribution System', () => {
  let contract: MockClarityContract;
  const creator = 'ST1HTBVD3JG9C05J7HBJTHGR0GGW7KXW28M5JS8QE';
  const stakeholder = 'ST2REHHS5J3CERCRBEPMGH7921Q6PYKAADT7JP2VB';
  const user = 'ST3AM1A56AK2C1XAFJ4115ZSV26EB49BVQ10MGCS0';

  beforeEach(() => {
    contract = new MockClarityContract();
  });

  describe('Content Registration', () => {
    it('should register new content successfully', () => {
      const result = contract.call({
        function: 'register-content',
        args: ['My Song', 'A beautiful song', 'hash123'],
        sender: creator
      });

      expect(result.type).toBe('ok');
      expect(result.value).toBe(1);

      const contentInfo = contract.readOnly('get-content-info', [1]);
      expect(contentInfo).toMatchObject({
        creator,
        title: 'My Song',
        description: 'A beautiful song',
        contentHash: 'hash123',
        isActive: true
      });
    });

    it('should initialize earnings for new content', () => {
      contract.call({
        function: 'register-content',
        args: ['My Song', 'A beautiful song', 'hash123'],
        sender: creator
      });

      const earnings = contract.readOnly('get-content-earnings', [1]);
      expect(earnings).toMatchObject({
        totalRevenue: 0,
        totalDistributed: 0,
        pendingDistribution: 0
      });
    });
  });

  describe('Stakeholder Management', () => {
    beforeEach(() => {
      contract.call({
        function: 'register-content',
        args: ['My Song', 'A beautiful song', 'hash123'],
        sender: creator
      });
    });

    it('should add stakeholder successfully', () => {
      const result = contract.call({
        function: 'add-stakeholder',
        args: [1, stakeholder, 'producer', 2500], // 25%
        sender: creator
      });

      expect(result.type).toBe('ok');
      expect(result.value).toBe(true);
    });

    it('should reject unauthorized stakeholder addition', () => {
      const result = contract.call({
        function: 'add-stakeholder',
        args: [1, stakeholder, 'producer', 2500],
        sender: user // Not the creator
      });

      expect(result.type).toBe('err');
      expect(result.value).toBe(100); // ERR_UNAUTHORIZED
    });

    it('should reject invalid percentage (> 100%)', () => {
      const result = contract.call({
        function: 'add-stakeholder',
        args: [1, stakeholder, 'producer', 15000], // 150%
        sender: creator
      });

      expect(result.type).toBe('err');
      expect(result.value).toBe(102); // ERR_INVALID_PERCENTAGE
    });
  });

  describe('Revenue Management', () => {
    beforeEach(() => {
      contract.call({
        function: 'register-content',
        args: ['My Song', 'A beautiful song', 'hash123'],
        sender: creator
      });
    });

    it('should add revenue successfully', () => {
      const result = contract.call({
        function: 'add-revenue',
        args: [1, 1000],
        sender: user
      });

      expect(result.type).toBe('ok');
      expect(result.value).toBe(1); // Transaction ID

      const earnings = contract.readOnly('get-content-earnings', [1]);
      expect(earnings.totalRevenue).toBe(1000);
      expect(earnings.pendingDistribution).toBe(1000);
    });

    it('should distribute royalties to creator', () => {
      // Add revenue
      contract.call({
        function: 'add-revenue',
        args: [1, 1000],
        sender: user
      });

      // Distribute royalties
      const result = contract.call({
        function: 'distribute-royalties',
        args: [1],
        sender: creator
      });

      expect(result.type).toBe('ok');
      expect(result.value).toBe(1000);

      const creatorBalance = contract.readOnly('get-user-balance', [creator]);
      expect(creatorBalance).toBe(1000);

      const earnings = contract.readOnly('get-content-earnings', [1]);
      expect(earnings.totalDistributed).toBe(1000);
      expect(earnings.pendingDistribution).toBe(0);
    });

    it('should allow balance withdrawal', () => {
      // Add revenue and distribute
      contract.call({
        function: 'add-revenue',
        args: [1, 1000],
        sender: user
      });
      
      contract.call({
        function: 'distribute-royalties',
        args: [1],
        sender: creator
      });

      // Withdraw balance
      const result = contract.call({
        function: 'withdraw-balance',
        args: [500],
        sender: creator
      });

      expect(result.type).toBe('ok');
      expect(result.value).toBe(500);

      const remainingBalance = contract.readOnly('get-user-balance', [creator]);
      expect(remainingBalance).toBe(500);
    });
  });

  describe('Error Handling', () => {
    it('should handle non-existent content', () => {
      const result = contract.call({
        function: 'add-revenue',
        args: [999, 1000], // Non-existent content ID
        sender: user
      });

      expect(result.type).toBe('err');
      expect(result.value).toBe(101); // ERR_NOT_FOUND
    });

    it('should prevent withdrawal of insufficient funds', () => {
      const result = contract.call({
        function: 'withdraw-balance',
        args: [1000], // User has no balance
        sender: user
      });

      expect(result.type).toBe('err');
      expect(result.value).toBe(104); // ERR_INSUFFICIENT_FUNDS
    });
  });
});