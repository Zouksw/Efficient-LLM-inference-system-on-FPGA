"""E1: Jet-Tagger MLP -> hls4ml (Vitis backend) host-side C-simulation.

Pipeline (mirrors hls4ml-tutorial/1_getting_started/1a_train_keras.ipynb):
 1. Fetch OpenML 'hls4ml_lhc_jets_hlf' (16 high-level features, 5 jet classes).
 2. Train Keras MLP 16->64->32->32->5 (relu/softmax), Adam(1e-3), batch 1024.
    NOTE: notebook uses 20 epochs; we use 10 to bound runtime (noted in report).
 3. hls4ml.convert_from_keras_model: Backend='Vitis', ClockPeriod=5,
    IOType='io_parallel', ReuseFactor=1, Part=xczu9eg-ffvb1156-2-e (ZCU102).
 4. Host-side csim: hls_model.write() -> hls_model.compile() (bash build_lib.sh,
    host g++) -> hls_model.predict() via ctypes. No Vitis HLS needed.
"""
import os, sys, time, json

os.environ.setdefault('KERAS_BACKEND', 'tensorflow')
import numpy as np

# hls4ml 0.8.1 graph.py references np.float_ (removed in numpy>=2.0) -> shim
if not hasattr(np, 'float_'):
    np.float_ = np.float64

T0 = time.time()
def log(msg):
    print(f'[{time.time()-T0:8.1f}s] {msg}', flush=True)

BASE = os.path.dirname(os.path.abspath(__file__))
DATA = os.path.join(BASE, 'data', 'jet-tagging')
MODELS = os.path.join(BASE, 'models')
PRJ = os.path.join(BASE, 'jettagger-prj')
N_EVAL = 10000  # test samples evaluated in csim (ctypes per-sample loop)
EPOCHS = int(os.environ.get('EPOCHS', '10'))
os.makedirs(DATA, exist_ok=True)
os.makedirs(MODELS, exist_ok=True)

# ---------------- 1) data ----------------
cache = os.path.join(DATA, 'jets_cache.npz')
if os.path.exists(cache):
    d = np.load(cache, allow_pickle=True)
    X, y_str = d['X'], d['y_str']
    log(f'data from cache: X={X.shape}')
else:
    from sklearn.datasets import fetch_openml
    def _fetch():
        try:
            return fetch_openml('hls4ml_lhc_jets_hlf')
        except Exception as e:
            log(f'direct fetch_openml failed ({e}); retrying via proxy 127.0.0.1:7897')
            os.environ['HTTP_PROXY'] = os.environ['HTTPS_PROXY'] = 'http://127.0.0.1:7897'
            return fetch_openml('hls4ml_lhc_jets_hlf')
    data = _fetch()
    X = np.asarray(data['data'], dtype=np.float64)
    y_str = np.asarray(data['target'], dtype='U')
    np.savez(cache, X=X, y_str=y_str)
    log(f'data fetched: X={X.shape}, classes={sorted(set(y_str.tolist()))}')

from sklearn.model_selection import train_test_split
from sklearn.preprocessing import LabelEncoder, StandardScaler
from sklearn.metrics import accuracy_score

classes = sorted(set(y_str.tolist()))
le = LabelEncoder().fit(classes)
y = np.eye(5)[le.transform(y_str)]
X_train_val, X_test, y_train_val, y_test = train_test_split(X, y, test_size=0.2, random_state=42)
scaler = StandardScaler()
X_train_val = scaler.fit_transform(X_train_val)
X_test = scaler.transform(X_test)

# ---------------- 2) model (identical architecture to tutorial notebook) ----------------
import keras
from keras.models import Sequential
from keras.layers import Dense
from keras.optimizers import Adam

model = Sequential()
model.add(Dense(64, input_shape=(16,), name='fc1', activation='relu'))
model.add(Dense(32, name='fc2', activation='relu'))
model.add(Dense(32, name='fc3', activation='relu'))
model.add(Dense(5, name='output', activation='softmax'))
model.summary()

h5_path = os.path.join(MODELS, 'jettagger_keras.h5')
if os.path.exists(h5_path):
    model = keras.models.load_model(h5_path)
    log('loaded cached trained model jettagger_keras.h5')
else:
    model.compile(optimizer=Adam(learning_rate=1e-3), loss='categorical_crossentropy', metrics=['accuracy'])
    hist = model.fit(X_train_val, y_train_val, batch_size=1024, epochs=EPOCHS,
                     validation_split=0.25, shuffle=True, verbose=2)
    try:
        model.save(h5_path)
        log(f'model saved: {h5_path}')
    except Exception as e:
        log(f'WARNING: h5 save failed ({e}); continuing with in-memory model')

y_keras_full = model.predict(X_test, verbose=0)
acc_keras_full = accuracy_score(np.argmax(y_test, axis=1), np.argmax(y_keras_full, axis=1))
log(f'Keras test accuracy (full {len(X_test)} samples): {acc_keras_full:.4f}')

# ---------------- 3) hls4ml conversion ----------------
import hls4ml
from hls4ml.utils.config import config_from_keras_model
from hls4ml.converters import convert_from_keras_model

log(f'hls4ml version: {hls4ml.__version__}')

# hls4ml 0.8.1 keras reader expects Keras-2 style layer configs
# ('batch_input_shape'); Keras 3 to_json() emits 'batch_shape'. Rebuild the
# model with tf_keras (Keras 2 API) and transfer weights layer-by-layer.
import tf_keras
def _to_tf_keras(kmodel):
    tm = tf_keras.models.Sequential(name=kmodel.name)
    tm.add(tf_keras.layers.Input(shape=(16,), name='input1'))
    for layer in kmodel.layers:
        cfg = layer.get_config()
        tm.add(tf_keras.layers.Dense(cfg['units'], activation=cfg['activation'],
                                     use_bias=cfg.get('use_bias', True), name=cfg['name']))
    tm.build((None, 16))
    tm_dense = {l.name: l for l in tm.layers if isinstance(l, tf_keras.layers.Dense)}
    for src in kmodel.layers:
        if isinstance(src, keras.layers.Dense):
            tm_dense[src.name].set_weights(src.get_weights())
    return tm

model4ml = _to_tf_keras(model)
log('model rebuilt with tf_keras for hls4ml conversion')

config = config_from_keras_model(model4ml, granularity='model', backend='Vitis')
config['Model']['ReuseFactor'] = 1
config['Model']['Strategy'] = 'Latency'
log('hls_config: ' + json.dumps(config, default=str))

hls_model = convert_from_keras_model(
    model4ml,
    hls_config=config,
    output_dir=PRJ,
    project_name='jettagger',
    part='xczu9eg-ffvb1156-2-e',
    io_type='io_parallel',
    backend='Vitis',
    clock_period=5,
)
hls_model.write()
log(f'hls4ml project written: {PRJ}')

# ---------------- 4) host-side csim ----------------
X_eval = np.ascontiguousarray(X_test[:N_EVAL], dtype=np.float32)
y_eval_ref = y_test[:N_EVAL]

# Python>=3.8 ctypes does not search PATH for dependent DLLs
# (LOAD_LIBRARY_SEARCH_DEFAULT_DIRS). The host-compiled .so depends on MSYS2
# ucrt64 runtime DLLs (libstdc++-6.dll, libgcc_s_seh-1.dll, libwinpthread-1.dll),
# so register that directory explicitly before hls4ml loads the library.
for _d in [r'C:\msys64\ucrt64\bin']:
    if os.path.isdir(_d):
        os.add_dll_directory(_d)
        log(f'added DLL directory: {_d}')

log('compiling generated C++ with host compiler (bash build_lib.sh) ...')
hls_model.compile()
log('host compile OK')
y_hls = hls_model.predict(X_eval)

y_keras_eval = model.predict(X_eval, verbose=0)
acc_keras = accuracy_score(np.argmax(y_eval_ref, axis=1), np.argmax(y_keras_eval, axis=1))
acc_hls = accuracy_score(np.argmax(y_eval_ref, axis=1), np.argmax(y_hls, axis=1))
agree = np.mean(np.argmax(y_hls, axis=1) == np.argmax(y_keras_eval, axis=1))
mse = float(np.mean((y_hls - y_keras_eval) ** 2))

log(f'eval on first {N_EVAL} test samples:')
log(f'  Keras accuracy : {acc_keras:.4f}')
log(f'  hls4ml accuracy: {acc_hls:.4f}')
log(f'  argmax agreement keras vs hls4ml: {agree:.4f}')
log(f'  mse(keras, hls4ml outputs): {mse:.3e}')

summary = {
    'hls4ml_version': hls4ml.__version__,
    'keras_version': keras.__version__,
    'epochs': EPOCHS,
    'n_eval': N_EVAL,
    'acc_keras_full': float(acc_keras_full),
    'acc_keras_eval': float(acc_keras),
    'acc_hls_csim': float(acc_hls),
    'argmax_agreement': float(agree),
    'mse': mse,
}
with open(os.path.join(BASE, 'logs', 'csim_summary.json'), 'w') as f:
    json.dump(summary, f, indent=2)
log('summary written to logs/csim_summary.json')
print('CSIM_PASS')
