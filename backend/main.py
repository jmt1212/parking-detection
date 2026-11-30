"""Titik masuk lama yang memakai aplikasi PetraPark yang sama dengan launcher."""
if __package__:
    from .main2 import app
else:
    from main2 import app

if __name__ == "__main__":
    import uvicorn

    uvicorn.run(app, host="127.0.0.1", port=8001)
