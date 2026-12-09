import type { Atom, Update, untracked } from "@rbxts/charm";

export declare function invoke<A extends unknown[], R>(fn: (...args: A) => R, ...args: A): R;
export declare function invokeNested<A extends unknown[], R>(fn: (...args: A) => R, ...args: A): R;
export declare function protect<T>(fn: () => T, onFinally: () => void): T;
export declare function setErrorTracing(predicate: () => boolean): void;
export declare function forward<A extends unknown[], R>(
	fn: (...args: A) => R,
	around: (call: () => R) => R,
): (...args: A) => R;
export declare function isSignal(fn: Callback): boolean;
export declare function wrapAtom<T>(read: () => T, write: (update: Update<T>) => T): Atom<T>;
export declare function wrapComputed<T>(read: () => T, onRead: () => void): () => T;
export declare function createUntracked<S>(
	untrackedFn: typeof untracked,
	suspendTracking: () => S,
	resumeTracking: (suspended: S) => void,
): typeof untracked;
