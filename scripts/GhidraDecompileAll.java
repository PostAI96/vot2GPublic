import ghidra.app.decompiler.DecompInterface;
import ghidra.app.decompiler.DecompileOptions;
import ghidra.app.decompiler.DecompileResults;
import ghidra.app.script.GhidraScript;
import ghidra.program.model.address.Address;
import ghidra.program.model.data.*;
import ghidra.program.model.lang.Register;
import ghidra.program.model.listing.*;
import ghidra.program.model.listing.Function.FunctionUpdateType;
import ghidra.program.model.mem.Memory;
import ghidra.program.model.mem.MemoryBlock;
import ghidra.program.model.symbol.*;
import java.io.*;
import java.util.*;

public class GhidraDecompileAll extends GhidraScript {

    private DataTypeManager dtm;
    private DataType idType;
    private DataType selType;
    private DataType classType;
    private DataType boolType;
    private DataType ptrVoidType;
    private DataType cgPointType;
    private DataType cgSizeType;
    private DataType cgRectType;
    private DataType nsRangeType;
    private DataType objcSuperType;
    private DataType cfStringType;
    private Map<String, DataType> structCache = new HashMap<>();

    private static class CstrChunk {
        long start;
        byte[] bytes;
        CstrChunk(long start, byte[] bytes) {
            this.start = start;
            this.bytes = bytes;
        }
    }

    private static byte[] hexToBytes(String hex) {
        int len = hex.length();
        byte[] out = new byte[len / 2];
        for (int i = 0; i < out.length; i++) {
            int hi = Character.digit(hex.charAt(2 * i), 16);
            int lo = Character.digit(hex.charAt(2 * i + 1), 16);
            out[i] = (byte) ((hi << 4) | lo);
        }
        return out;
    }

    private String sanitizeLabel(String raw) {
        String s = raw.replaceAll("[^A-Za-z0-9_]", "_").replaceAll("_+", "_");
        if (s.startsWith("_")) {
            s = s.substring(1);
        }
        if (s.isEmpty()) {
            return "lbl";
        }
        if (s.length() > 80) {
            s = s.substring(0, 80);
        }
        return s;
    }

    private DataType findExistingType(String name) {
        List<DataType> found = new ArrayList<>();
        dtm.findDataTypes(name, found);
        for (DataType dt : found) {
            if (dt.getName().equals(name)) {
                return dt;
            }
        }
        return null;
    }

    private boolean isPointerLike(DataType dt) {
        if (dt instanceof Pointer) {
            return true;
        }
        if (dt instanceof TypeDef) {
            return isPointerLike(((TypeDef) dt).getBaseDataType());
        }
        return false;
    }

    private void initDataTypes() {
        dtm = currentProgram.getDataTypeManager();
        CategoryPath cp = new CategoryPath("/vo2g");

        ptrVoidType = new PointerDataType(VoidDataType.dataType, 4, dtm);

        DataType exId = findExistingType("ID");
        idType = (exId != null && exId.getLength() == 4 && isPointerLike(exId))
            ? exId
            : dtm.addDataType(new TypedefDataType(cp, "ID", ptrVoidType, dtm), DataTypeConflictHandler.KEEP_HANDLER);

        DataType exSel = findExistingType("SEL");
        selType = (exSel != null && exSel.getLength() == 4 && isPointerLike(exSel))
            ? exSel
            : dtm.addDataType(new TypedefDataType(cp, "SEL", new PointerDataType(CharDataType.dataType, 4, dtm), dtm), DataTypeConflictHandler.KEEP_HANDLER);

        DataType exCls = findExistingType("Class");
        classType = (exCls != null && exCls.getLength() == 4 && isPointerLike(exCls))
            ? exCls
            : dtm.addDataType(new TypedefDataType(cp, "Class", ptrVoidType, dtm), DataTypeConflictHandler.KEEP_HANDLER);

        boolType = dtm.addDataType(new TypedefDataType(cp, "BOOL", SignedByteDataType.dataType, dtm), DataTypeConflictHandler.KEEP_HANDLER);

        DataType exPt = findExistingType("CGPoint");
        if (exPt != null && exPt.getLength() == 8) {
            cgPointType = exPt;
        } else {
            StructureDataType st = new StructureDataType(cp, "CGPoint", 0, dtm);
            st.add(FloatDataType.dataType, 4, "x", null);
            st.add(FloatDataType.dataType, 4, "y", null);
            cgPointType = dtm.addDataType(st, DataTypeConflictHandler.KEEP_HANDLER);
        }

        DataType exSz = findExistingType("CGSize");
        if (exSz != null && exSz.getLength() == 8) {
            cgSizeType = exSz;
        } else {
            StructureDataType st = new StructureDataType(cp, "CGSize", 0, dtm);
            st.add(FloatDataType.dataType, 4, "width", null);
            st.add(FloatDataType.dataType, 4, "height", null);
            cgSizeType = dtm.addDataType(st, DataTypeConflictHandler.KEEP_HANDLER);
        }

        DataType exRect = findExistingType("CGRect");
        if (exRect != null && exRect.getLength() == 16) {
            cgRectType = exRect;
        } else {
            StructureDataType st = new StructureDataType(cp, "CGRect", 0, dtm);
            st.add(cgPointType, 8, "origin", null);
            st.add(cgSizeType, 8, "size", null);
            cgRectType = dtm.addDataType(st, DataTypeConflictHandler.KEEP_HANDLER);
        }

        DataType exRng = findExistingType("_NSRange");
        if (exRng != null && exRng.getLength() == 8) {
            nsRangeType = exRng;
        } else {
            StructureDataType st = new StructureDataType(cp, "_NSRange", 0, dtm);
            st.add(UnsignedIntegerDataType.dataType, 4, "location", null);
            st.add(UnsignedIntegerDataType.dataType, 4, "length", null);
            nsRangeType = dtm.addDataType(st, DataTypeConflictHandler.KEEP_HANDLER);
        }

        DataType exSup = findExistingType("objc_super");
        if (exSup != null && exSup.getLength() == 8) {
            objcSuperType = exSup;
        } else {
            StructureDataType st = new StructureDataType(cp, "objc_super", 0, dtm);
            st.add(idType, 4, "receiver", null);
            st.add(classType, 4, "super_class", null);
            objcSuperType = dtm.addDataType(st, DataTypeConflictHandler.KEEP_HANDLER);
        }

        StructureDataType cfs = new StructureDataType(cp, "CFString", 0, dtm);
        cfs.add(ptrVoidType, 4, "isa", null);
        cfs.add(UnsignedIntegerDataType.dataType, 4, "info", null);
        cfs.add(new PointerDataType(CharDataType.dataType, 4, dtm), 4, "data", null);
        cfs.add(UnsignedIntegerDataType.dataType, 4, "length", null);
        cfStringType = dtm.addDataType(cfs, DataTypeConflictHandler.KEEP_HANDLER);
    }

    private DataType parseObjCType(String enc, int[] pos, boolean isPointerPointee) {
        int n = enc.length();
        while (pos[0] < n) {
            char q = enc.charAt(pos[0]);
            if (q == 'r' || q == 'n' || q == 'N' || q == 'o' || q == 'O' || q == 'R' || q == 'V') {
                pos[0]++;
            } else {
                break;
            }
        }
        if (pos[0] >= n) {
            return VoidDataType.dataType;
        }
        char c = enc.charAt(pos[0]++);
        switch (c) {
            case 'v': return VoidDataType.dataType;
            case '@': {
                if (pos[0] < n && enc.charAt(pos[0]) == '"') {
                    pos[0]++;
                    while (pos[0] < n && enc.charAt(pos[0]) != '"') pos[0]++;
                    if (pos[0] < n) pos[0]++;
                }
                return idType;
            }
            case ':': return selType;
            case '#': return classType;
            case 'c': return boolType;
            case 'C': return ByteDataType.dataType;
            case 's': return ShortDataType.dataType;
            case 'S': return UnsignedShortDataType.dataType;
            case 'i': return IntegerDataType.dataType;
            case 'I': return UnsignedIntegerDataType.dataType;
            case 'l': return LongDataType.dataType;
            case 'L': return UnsignedLongDataType.dataType;
            case 'q': return LongLongDataType.dataType;
            case 'Q': return UnsignedLongLongDataType.dataType;
            case 'f': return FloatDataType.dataType;
            case 'd': return DoubleDataType.dataType;
            case 'B': return BooleanDataType.dataType;
            case '*': return new PointerDataType(CharDataType.dataType, 4, dtm);
            case '?': return isPointerPointee ? VoidDataType.dataType : ptrVoidType;
            case '^': {
                DataType pt = parseObjCType(enc, pos, true);
                if (pt == null || pt.getLength() == 0) {
                    return ptrVoidType;
                }
                return new PointerDataType(pt, 4, dtm);
            }
            case '[': {
                int count = 0;
                while (pos[0] < n && Character.isDigit(enc.charAt(pos[0]))) {
                    count = count * 10 + (enc.charAt(pos[0]++) - '0');
                }
                DataType elem = parseObjCType(enc, pos, false);
                while (pos[0] < n && enc.charAt(pos[0]) != ']') pos[0]++;
                if (pos[0] < n) pos[0]++;
                if (elem != null && elem.getLength() > 0 && count > 0) {
                    return new ArrayDataType(elem, count, elem.getLength(), dtm);
                }
                return VoidDataType.dataType;
            }
            case '{': {
                int start = pos[0] - 1;
                int depth = 1;
                int eqPos = -1;
                while (pos[0] < n && depth > 0) {
                    char ch = enc.charAt(pos[0]++);
                    if (ch == '"') {
                        while (pos[0] < n && enc.charAt(pos[0]) != '"') pos[0]++;
                        if (pos[0] < n) pos[0]++;
                    } else if (ch == '{') {
                        depth++;
                    } else if (ch == '}') {
                        depth--;
                    } else if (ch == '=' && depth == 1 && eqPos == -1) {
                        eqPos = pos[0] - 1;
                    }
                }
                int end = pos[0];
                String whole = enc.substring(start, end);
                String name = (eqPos > start) ? enc.substring(start + 1, eqPos) : enc.substring(start + 1, Math.max(start + 1, end - 1));
                if ("CGPoint".equals(name)) return cgPointType;
                if ("CGSize".equals(name)) return cgSizeType;
                if ("CGRect".equals(name)) return cgRectType;
                if ("_NSRange".equals(name)) return nsRangeType;
                if (eqPos == -1 || eqPos + 1 >= end - 1) {
                    // Opaque forward struct (e.g. {__CFString=})
                    return VoidDataType.dataType;
                }
                if (structCache.containsKey(whole)) {
                    return structCache.get(whole);
                }
                String body = enc.substring(eqPos + 1, end - 1);
                String safeName = name.equals("?") ? ("anon_" + Integer.toHexString(whole.hashCode())) : sanitizeLabel(name);
                StructureDataType st = new StructureDataType(new CategoryPath("/vo2g"), safeName, 0, dtm);
                int[] bpos = new int[]{0};
                int idx = 0;
                while (bpos[0] < body.length()) {
                    String fname = "field_" + idx;
                    if (body.charAt(bpos[0]) == '"') {
                        bpos[0]++;
                        int qStart = bpos[0];
                        while (bpos[0] < body.length() && body.charAt(bpos[0]) != '"') bpos[0]++;
                        fname = sanitizeLabel(body.substring(qStart, bpos[0]));
                        if (bpos[0] < body.length()) bpos[0]++;
                    }
                    DataType ft = parseObjCType(body, bpos, false);
                    if (ft == null || ft.getLength() <= 0) {
                        ft = UnsignedIntegerDataType.dataType;
                    }
                    st.add(ft, ft.getLength(), fname, null);
                    idx++;
                }
                if (st.getLength() <= 0) {
                    return VoidDataType.dataType;
                }
                DataType added = dtm.addDataType(st, DataTypeConflictHandler.KEEP_HANDLER);
                structCache.put(whole, added);
                return added;
            }
            default:
                return UnsignedIntegerDataType.dataType;
        }
    }

    private void skipDigits(String s, int[] pos) {
        while (pos[0] < s.length()) {
            char c = s.charAt(pos[0]);
            if (c == '+' || c == '-' || Character.isDigit(c)) {
                pos[0]++;
            } else {
                break;
            }
        }
    }

    private String resolveSoftFPConvention() {
        Collection<String> convs = currentProgram.getFunctionManager().getCallingConventionNames();
        if (convs != null && convs.contains("__stdcall_softfp")) {
            return "__stdcall_softfp";
        }
        return "__stdcall";
    }

    private boolean applyObjCMethodSignature(Function fn, String types, String softfpConv) {
        if (types == null || types.isEmpty()) {
            return false;
        }
        try {
            int[] pos = new int[]{0};
            DataType retType = parseObjCType(types, pos, false);
            if (retType == null) {
                retType = VoidDataType.dataType;
            }
            skipDigits(types, pos);

            List<DataType> argTypes = new ArrayList<>();
            while (pos[0] < types.length()) {
                DataType at = parseObjCType(types, pos, false);
                skipDigits(types, pos);
                if (at == null || at.getLength() <= 0) {
                    at = UnsignedIntegerDataType.dataType;
                }
                argTypes.add(at);
            }
            if (argTypes.size() < 2) {
                return false;
            }

            List<Variable> params = new ArrayList<>();
            for (int i = 0; i < argTypes.size(); i++) {
                String pname = (i == 0) ? "self" : (i == 1 ? "_cmd" : ("arg" + (i - 1)));
                params.add(new ParameterImpl(pname, argTypes.get(i), currentProgram, SourceType.USER_DEFINED));
            }
            Variable retVar = new ReturnParameterImpl(retType, currentProgram);
            fn.updateFunction(softfpConv, retVar, params, FunctionUpdateType.DYNAMIC_STORAGE_ALL_PARAMS, true, SourceType.USER_DEFINED);
            return true;
        } catch (Exception e) {
            return false;
        }
    }

    private void applyMsgSendSignature(Function fn, String softfpConv) throws Exception {
        String name = fn.getName();
        boolean isSuper = name.contains("Super");
        boolean isStret = name.contains("_stret");
        List<Variable> params = new ArrayList<>();
        if (isStret) {
            params.add(new ParameterImpl("stretAddr", ptrVoidType, currentProgram, SourceType.USER_DEFINED));
        }
        params.add(new ParameterImpl(isSuper ? "super" : "self", isSuper ? new PointerDataType(objcSuperType, 4, dtm) : idType, currentProgram, SourceType.USER_DEFINED));
        params.add(new ParameterImpl("op", selType, currentProgram, SourceType.USER_DEFINED));
        DataType retDt = isStret ? VoidDataType.dataType : idType;
        fn.updateFunction(softfpConv, new ReturnParameterImpl(retDt, currentProgram), params, FunctionUpdateType.DYNAMIC_STORAGE_ALL_PARAMS, true, SourceType.USER_DEFINED);
        fn.setVarArgs(true);
    }

    private void applyMsgSendSignatures(String softfpConv) throws Exception {
        for (Function fn : currentProgram.getFunctionManager().getFunctions(true)) {
            String nm = fn.getName();
            if (nm.equals("_objc_msgSend") || nm.equals("_objc_msgSend_stret") ||
                nm.equals("_objc_msgSendSuper2") || nm.equals("_objc_msgSendSuper2_stret") ||
                nm.equals("_objc_msgSendSuper") || nm.equals("_objc_msgSendSuper_stret")) {
                applyMsgSendSignature(fn, softfpConv);
                if (fn.isThunk() && fn.getThunkedFunction(false) != null) {
                    applyMsgSendSignature(fn.getThunkedFunction(false), softfpConv);
                }
            }
        }
        for (Function fn : currentProgram.getFunctionManager().getExternalFunctions()) {
            String nm = fn.getName();
            if (nm.equals("_objc_msgSend") || nm.equals("_objc_msgSend_stret") ||
                nm.equals("_objc_msgSendSuper2") || nm.equals("_objc_msgSendSuper2_stret") ||
                nm.equals("_objc_msgSendSuper") || nm.equals("_objc_msgSendSuper_stret")) {
                applyMsgSendSignature(fn, softfpConv);
            }
        }
    }

    private void applySoftFPToRemainingFunctions(String softfpConv) {
        if (!"__stdcall_softfp".equals(softfpConv)) {
            return;
        }
        for (Function fn : currentProgram.getFunctionManager().getFunctions(true)) {
            String cc = fn.getCallingConventionName();
            if (cc == null || cc.equals("unknown") || cc.equals("default") ||
                cc.equals("__stdcall") || cc.equals("__thiscall")) {
                try {
                    fn.setCallingConvention(softfpConv);
                } catch (Exception ignored) {
                }
            }
        }
        for (Function fn : currentProgram.getFunctionManager().getExternalFunctions()) {
            String cc = fn.getCallingConventionName();
            if (cc == null || cc.equals("unknown") || cc.equals("default") ||
                cc.equals("__stdcall") || cc.equals("__thiscall")) {
                try {
                    fn.setCallingConvention(softfpConv);
                } catch (Exception ignored) {
                }
            }
        }
    }

    private boolean isMapped(long addrVal) {
        MemoryBlock b = currentProgram.getMemory().getBlock(toAddr(addrVal));
        return b != null && !b.isExternalBlock();
    }

    private boolean overlapsMemory(long start, long end) {
        for (MemoryBlock b : currentProgram.getMemory().getBlocks()) {
            long bs = b.getStart().getOffset();
            long be = b.getEnd().getOffset() + 1L;
            if (start < be && bs < end) {
                return true;
            }
        }
        return false;
    }

    private void installCstrOverlays(List<CstrChunk> rawChunks) throws Exception {
        if (rawChunks.isEmpty()) {
            return;
        }
        Memory mem = currentProgram.getMemory();
        List<CstrChunk> filtered = new ArrayList<>();
        for (CstrChunk c : rawChunks) {
            if (!overlapsMemory(c.start, c.start + c.bytes.length)) {
                filtered.add(c);
            }
        }
        if (filtered.isEmpty()) {
            return;
        }
        filtered.sort(Comparator.comparingLong(a -> a.start));

        List<long[]> mergedRanges = new ArrayList<>();
        List<List<CstrChunk>> mergedGroups = new ArrayList<>();
        for (CstrChunk c : filtered) {
            long cEnd = c.start + c.bytes.length;
            if (!mergedRanges.isEmpty()) {
                long[] last = mergedRanges.get(mergedRanges.size() - 1);
                long gap = c.start - last[1];
                if (gap <= 256L && !overlapsMemory(last[0], Math.max(last[1], cEnd))) {
                    last[1] = Math.max(last[1], cEnd);
                    mergedGroups.get(mergedGroups.size() - 1).add(c);
                    continue;
                }
            }
            mergedRanges.add(new long[]{c.start, cEnd});
            List<CstrChunk> grp = new ArrayList<>();
            grp.add(c);
            mergedGroups.add(grp);
        }

        for (int idx = 0; idx < mergedRanges.size(); idx++) {
            long start = mergedRanges.get(idx)[0];
            long end = mergedRanges.get(idx)[1];
            int len = (int) (end - start);
            byte[] buf = new byte[len];
            for (CstrChunk c : mergedGroups.get(idx)) {
                int off = (int) (c.start - start);
                System.arraycopy(c.bytes, 0, buf, off, c.bytes.length);
            }
            try {
                MemoryBlock blk = mem.createInitializedBlock(
                    "__dsc_cstr_" + idx,
                    toAddr(start),
                    new ByteArrayInputStream(buf),
                    len,
                    monitor,
                    false
                );
                blk.setRead(true);
                blk.setWrite(false);
                blk.setExecute(false);
                for (CstrChunk c : mergedGroups.get(idx)) {
                    try {
                        createAsciiString(toAddr(c.start));
                    } catch (Exception ignored) {
                    }
                }
            } catch (Exception e) {
                println("WARN CSTR overlay failed at 0x" + Long.toHexString(start) + ": " + e.getMessage());
            }
        }
    }

    private void configureSectionMutabilityAndSlots() {
        Memory mem = currentProgram.getMemory();
        Listing listing = currentProgram.getListing();

        // Keep __objc_const, __cfstring, and __nl_symbol_ptr writable so symbolic names persist.
        for (MemoryBlock b : mem.getBlocks()) {
            String nm = b.getName();
            if (nm.equals("__objc_selrefs") || nm.equals("__objc_classrefs") || nm.equals("__objc_superrefs") || nm.equals("__const")) {
                b.setWrite(false);
            } else if (nm.equals("__objc_const") || nm.equals("__cfstring") || nm.equals("__nl_symbol_ptr")) {
                b.setWrite(true);
            }
        }

        // For pointer slots inside RO pointer tables: if slot value is 0 or points outside memory/EXTERNAL,
        // mark that individual Data item mutable (NORMAL) so it renders as its symbol name instead of 0.
        for (String secName : new String[]{"__objc_selrefs", "__objc_classrefs", "__objc_superrefs"}) {
            MemoryBlock b = mem.getBlock(secName);
            if (b == null) {
                continue;
            }
            long start = b.getStart().getOffset();
            long end = b.getEnd().getOffset();
            DataType slotType = secName.equals("__objc_selrefs") ? selType : classType;
            for (long va = start; va + 3 <= end; va += 4) {
                Address a = toAddr(va);
                int val = 0;
                try {
                    val = mem.getInt(a);
                } catch (Exception ignored) {
                }
                long uval = val & 0xFFFFFFFFL;
                boolean hasValidTarget = (uval != 0L && isMapped(uval));
                if (!hasValidTarget) {
                    for (Reference r : currentProgram.getReferenceManager().getReferencesFrom(a)) {
                        if (r.isExternalReference()) {
                            hasValidTarget = true;
                            break;
                        }
                    }
                }
                try {
                    Data existing = listing.getDataAt(a);
                    if (existing == null || existing.getLength() != 4 || !(existing.getDataType() instanceof Pointer)) {
                        clearListing(a, a.add(3));
                        existing = createData(a, slotType);
                    }
                    if (!hasValidTarget) {
                        MutabilitySettingsDefinition.DEF.setChoice(existing, MutabilitySettingsDefinition.NORMAL);
                    } else {
                        MutabilitySettingsDefinition.DEF.setChoice(existing, MutabilitySettingsDefinition.CONSTANT);
                    }
                } catch (Exception ignored) {
                }
            }
        }
    }

    private int[] resolveAllPIC(Map<Long, String> labelKinds) {
        Memory mem = currentProgram.getMemory();
        Listing listing = currentProgram.getListing();
        ReferenceManager rm = currentProgram.getReferenceManager();
        MemoryBlock textBlock = mem.getBlock("__text");
        MemoryBlock selBlock = mem.getBlock("__objc_selrefs");
        MemoryBlock clsBlock = mem.getBlock("__objc_classrefs");
        MemoryBlock supBlock = mem.getBlock("__objc_superrefs");
        MemoryBlock cfBlock = mem.getBlock("__cfstring");
        MemoryBlock ivarBlock = mem.getBlock("__objc_const");
        Register pcReg = currentProgram.getLanguage().getProgramCounter();

        int picTotal = 0;
        int picResolved = 0;
        int picSelIn = 0;
        int picSelOut = 0;
        int picInvalid = 0;

        if (textBlock == null) {
            return new int[]{0, 0, 0, 0, 0};
        }

        FunctionIterator funcs = currentProgram.getFunctionManager().getFunctions(true);
        while (funcs.hasNext() && !monitor.isCancelled()) {
            Function fn = funcs.next();
            if (fn.isExternal() || fn.isThunk()) {
                continue;
            }
            Map<Register, Address> lastPool = new HashMap<>();
            InstructionIterator it = listing.getInstructions(fn.getBody(), true);
            boolean prevEndedBlock = false;
            while (it.hasNext()) {
                Instruction ins = it.next();
                if (prevEndedBlock || rm.hasReferencesTo(ins.getAddress())) {
                    lastPool.clear();
                }
                prevEndedBlock = ins.getFlowType().isTerminal() || ins.getFlowType().isJump();

                String mn = ins.getMnemonicString();
                if (mn.startsWith("ldr") && ins.getNumOperands() >= 2) {
                    Object[] op0 = ins.getOpObjects(0);
                    if (op0.length == 1 && op0[0] instanceof Register) {
                        Register reg = (Register) op0[0];
                        Address pool = null;
                        for (Reference r : ins.getOperandReferences(1)) {
                            if (r.getReferenceType().isData() && textBlock.contains(r.getToAddress())) {
                                pool = r.getToAddress();
                                break;
                            }
                        }
                        if (pool != null) {
                            lastPool.put(reg, pool);
                        } else {
                            lastPool.remove(reg);
                        }
                        continue;
                    }
                }

                if (mn.equals("add") && ins.getNumOperands() >= 2) {
                    Object[] op0 = ins.getOpObjects(0);
                    Object[] opLast = ins.getOpObjects(ins.getNumOperands() - 1);
                    if (op0.length == 1 && op0[0] instanceof Register &&
                        opLast.length == 1 && opLast[0].equals(pcReg)) {
                        Register reg = (Register) op0[0];
                        picTotal++;
                        Address pool = lastPool.remove(reg);
                        if (pool != null) {
                            try {
                                int lit = mem.getInt(pool);
                                long pcOff = (ins.getLength() == 2) ? 4L : 8L;
                                long targetVal = (lit + ins.getAddress().getOffset() + pcOff) & 0xFFFFFFFFL;
                                Address target = toAddr(targetVal);
                                MemoryBlock tb = mem.getBlock(target);
                                if (tb == null || tb.isExternalBlock()) {
                                    picInvalid++;
                                    println("PIC_INVALID @ " + ins.getAddress() + " -> 0x" + Long.toHexString(targetVal));
                                } else {
                                    // Mark literal pool entry constant
                                    Data pd = listing.getDataAt(pool);
                                    if (pd == null || pd.getLength() != 4) {
                                        clearListing(pool, pool.add(3));
                                        pd = createData(pool, UnsignedIntegerDataType.dataType);
                                    }
                                    MutabilitySettingsDefinition.DEF.setChoice(pd, MutabilitySettingsDefinition.CONSTANT);

                                    // Set primary DATA reference on add rX, pc
                                    int opIdx = ins.getNumOperands() - 1;
                                    Reference nr = rm.addMemoryReference(ins.getAddress(), target, RefType.DATA, SourceType.USER_DEFINED, opIdx);
                                    rm.setPrimary(nr, true);
                                    picResolved++;

                                    String kindLabel = labelKinds.get(targetVal);
                                    if (kindLabel != null && kindLabel.startsWith("sel_")) {
                                        if (selBlock != null && selBlock.contains(target) && (targetVal & 3L) == 0L) {
                                            picSelIn++;
                                        } else {
                                            picSelOut++;
                                            println("WARN_SEL_OUTSIDE @ " + ins.getAddress() + " -> 0x" + Long.toHexString(targetVal) + " block=" + tb.getName());
                                        }
                                    } else if (kindLabel != null && kindLabel.startsWith("CFSTR_") && cfBlock != null && cfBlock.contains(target)) {
                                        if (listing.getDataAt(target) == null) {
                                            try {
                                                createData(target, cfStringType);
                                            } catch (Exception ignored) {
                                            }
                                        }
                                    } else if (kindLabel != null && kindLabel.startsWith("ivar_") && ivarBlock != null && ivarBlock.contains(target)) {
                                        if (listing.getDataAt(target) == null) {
                                            try {
                                                createData(target, IntegerDataType.dataType);
                                            } catch (Exception ignored) {
                                            }
                                        }
                                    } else if (kindLabel != null && kindLabel.startsWith("cls_") && clsBlock != null && !clsBlock.contains(target)) {
                                        println("WARN_CLS_OUTSIDE @ " + ins.getAddress() + " -> " + target);
                                    } else if (kindLabel != null && kindLabel.startsWith("sup_") && supBlock != null && !supBlock.contains(target)) {
                                        println("WARN_SUP_OUTSIDE @ " + ins.getAddress() + " -> " + target);
                                    }
                                }
                            } catch (Exception e) {
                                picInvalid++;
                            }
                        }
                        continue;
                    }
                }

                for (Object res : ins.getResultObjects()) {
                    if (res instanceof Register) {
                        lastPool.remove(res);
                    }
                }
            }
        }
        return new int[]{picTotal, picResolved, picSelIn, picSelOut, picInvalid};
    }

    @Override
    public void run() throws Exception {
        String[] args = getScriptArgs();
        String outPath = (args != null && args.length > 0) ? args[0] : (currentProgram.getName() + ".c");
        String annPath = (args != null && args.length > 1 && !args[1].isEmpty()) ? args[1] : null;

        initDataTypes();

        Map<Long, String> funcNames = new HashMap<>();
        Map<Long, String> funcTypes = new HashMap<>();
        Map<Long, String> labelKinds = new HashMap<>();
        List<CstrChunk> cstrChunks = new ArrayList<>();

        if (annPath != null) {
            try (BufferedReader br = new BufferedReader(new FileReader(annPath))) {
                String line;
                while ((line = br.readLine()) != null) {
                    String[] parts = line.split("\t", 4);
                    if (parts.length < 3) {
                        continue;
                    }
                    long addrVal = Long.decode(parts[0]);
                    String kind = parts[1];
                    String label = parts[2];
                    String comment = (parts.length >= 4) ? parts[3] : "";

                    if ("CSTR".equals(kind) && !comment.isEmpty()) {
                        cstrChunks.add(new CstrChunk(addrVal, hexToBytes(comment)));
                        continue;
                    }

                    Address addr = toAddr(addrVal);
                    if ("FUNC".equals(kind)) {
                        funcNames.put(addrVal, label);
                        if (!comment.isEmpty()) {
                            funcTypes.put(addrVal, comment);
                        }
                        Function fn = getFunctionAt(addr);
                        if (fn == null) {
                            fn = createFunction(addr, sanitizeLabel(label));
                        } else if (fn.getName().startsWith("FUN_")) {
                            fn.setName(sanitizeLabel(label), SourceType.USER_DEFINED);
                        }
                    } else if ("LABEL".equals(kind)) {
                        labelKinds.put(addrVal, label);
                        if (isMapped(addrVal)) {
                            Symbol cur = getSymbolAt(addr);
                            boolean keepExisting = cur != null && cur.getSource() != SourceType.DEFAULT &&
                                !cur.getName().startsWith("DAT_") && !cur.getName().startsWith("PTR_") &&
                                !cur.getName().startsWith("LAB_") && !cur.getName().startsWith("s_") &&
                                !cur.getName().startsWith("DWORD_");
                            try {
                                Symbol created = createLabel(addr, sanitizeLabel(label), false);
                                if (!keepExisting && created != null) {
                                    created.setPrimary();
                                }
                            } catch (Exception ignored) {
                            }
                        }
                    }
                    if (!comment.isEmpty() && isMapped(addrVal)) {
                        setEOLComment(addr, comment);
                    }
                }
            }
        }

        // Overlay coalesced shared-cache strings needed by decached dylibs
        installCstrOverlays(cstrChunks);

        // Apply ObjC runtime message-send signatures, softfp convention, and per-method signatures
        String softfpConv = resolveSoftFPConvention();
        applySoftFPToRemainingFunctions(softfpConv);
        applyMsgSendSignatures(softfpConv);
        int funcsTyped = 0;
        for (Map.Entry<Long, String> entry : funcTypes.entrySet()) {
            Function fn = getFunctionAt(toAddr(entry.getKey()));
            if (fn != null && !fn.isExternal() && !fn.isThunk()) {
                if (applyObjCMethodSignature(fn, entry.getValue(), softfpConv)) {
                    funcsTyped++;
                }
            }
        }

        // Resolve Thumb-2 PIC pairs, validate targets, and mark RO/RW pointer sections properly
        int[] picStats = resolveAllPIC(labelKinds);
        configureSectionMutabilityAndSlots();

        DecompileOptions opts = new DecompileOptions();
        opts.grabFromProgram(currentProgram);
        opts.setRespectReadOnly(true);
        DecompInterface ifc = new DecompInterface();
        ifc.setOptions(opts);
        ifc.openProgram(currentProgram);

        try (BufferedWriter bw = new BufferedWriter(new FileWriter(outPath))) {
            bw.write("// Decompiled by Ghidra 12.1.4 from " + currentProgram.getName() + "\n");
            bw.write(String.format(
                "// PIC stats: total=%d resolved=%d sel_in_selrefs=%d sel_outside_selrefs=%d invalid=%d funcs_typed=%d\n\n",
                picStats[0], picStats[1], picStats[2], picStats[3], picStats[4], funcsTyped
            ));
            FunctionIterator funcs = currentProgram.getFunctionManager().getFunctions(true);
            int count = 0;
            while (funcs.hasNext() && !monitor.isCancelled()) {
                Function fn = funcs.next();
                if (fn.isExternal() || fn.isThunk()) {
                    continue;
                }
                long entry = fn.getEntryPoint().getOffset();
                String pretty = funcNames.getOrDefault(entry, fn.getName(true));
                DecompileResults res = ifc.decompileFunction(fn, 60, monitor);
                if (res != null && res.decompileCompleted() && res.getDecompiledFunction() != null) {
                    bw.write(String.format("// @addr 0x%08x %s\n", entry, pretty));
                    bw.write(res.getDecompiledFunction().getC());
                    bw.write("\n");
                    count++;
                }
            }
            println("GhidraDecompileAll: wrote " + count + " functions to " + outPath);
        } finally {
            ifc.dispose();
        }
    }
}
