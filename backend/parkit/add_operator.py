"""Creates an operator or changes the password:

python -m parkit.add_operator LOGIN [--parking 1]
"""

import argparse
import getpass

from sqlalchemy import create_engine, delete, select
from sqlalchemy.orm import Session

from .config import Settings
from .models import UserAccount, UserParking, UserToken
from .operator_auth import hash_password

MIN_PASSWORD_LENGTH = 10


def save_operator(db: Session, login: str, password: str, parking_id: int) -> None:
    user = db.scalar(select(UserAccount).where(UserAccount.login == login))
    if user is None:
        user = UserAccount(login=login)
        db.add(user)
    user.password_hash = hash_password(password)
    db.flush()
    # Whoever knew the old password must log in again.
    db.execute(delete(UserToken).where(UserToken.user_id == user.id))
    db.merge(UserParking(user_id=user.id, parking_id=parking_id))
    db.commit()


def main() -> None:
    parser = argparse.ArgumentParser(description="Create an operator or change the password")
    parser.add_argument("login")
    parser.add_argument("--parking", type=int, default=1)
    args = parser.parse_args()
    password = getpass.getpass("Пароль: ")
    if len(password) < MIN_PASSWORD_LENGTH:
        parser.error(f"пароль должен быть не короче {MIN_PASSWORD_LENGTH} символов")
    if password != getpass.getpass("Ещё раз: "):
        parser.error("пароли не совпали")
    with Session(create_engine(Settings().database_url)) as db:
        save_operator(db, args.login, password, args.parking)
    print("Готово.")


if __name__ == "__main__":
    main()
